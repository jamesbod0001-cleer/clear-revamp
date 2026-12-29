import { fetchV3Refund, V3_PREFIX } from './flutterwave-v3';
import { getBaseUrl, listTransfersByReference } from './flutterwave.client';
import { isInsurancePayout } from './insurance-payout';
import { moneyRecord, moneyUpdate, settleMoneyFailure, settlePayout } from './payment-settlement';

export async function fetchOutflow(kind: 'Payout' | 'Refund', id: string, token: string, businessEnv: string) {
  if (typeof id !== 'string' || !/^[A-Za-z0-9_-]{1,150}$/.test(id)) throw new Error('Invalid provider outflow ID');
  const r = await fetch(`${getBaseUrl(businessEnv)}/${kind === 'Payout' ? 'transfers' : 'refunds'}/${encodeURIComponent(id)}`, {
    headers: { Authorization: `Bearer ${token}`, Accept: 'application/json' }, signal: AbortSignal.timeout(15000),
  });
  const body: any = await r.json().catch(() => null);
  if (!r.ok || !body?.data || body.data.id !== id) throw new Error('Provider outflow could not be verified');
  return body.data;
}
/** The provider must identify the same charge and amount. A failed refund may report zero returned. */
export async function verifiedRefundStatus(row: any, token: string, businessEnv: string) {
  const legacy = String(row.chargeId).startsWith(V3_PREFIX);
  const data = legacy ? await fetchV3Refund(row.flutterwaveRefundId) : await fetchOutflow('Refund', row.flutterwaveRefundId, token, businessEnv);
  const status = String(data.status).toLowerCase();
  const amount = data.amount_refunded;
  if (data.charge_id !== row.chargeId || !Number.isFinite(amount) ||
      (Math.abs(amount - row.amount) > 0.005 && !(status === 'failed' && amount === 0))) {
    throw new Error('Provider refund does not match reservation');
  }
  return legacy && status === 'completed-mpgs' ? 'completed' : status;
}

/** Only provider-queried facts settle local records. Pending or unknown results keep capacity reserved. */
export async function refreshOutflow(client: any, kind: 'Payout' | 'Refund', rowId: string, token: string, businessEnv: string) {
  const row = await moneyRecord(client, kind, rowId);
  const providerId = kind === 'Payout' ? await transferIdOf(client, row, token, businessEnv) : row.flutterwaveRefundId;
  if (!providerId) return;
  let status: string;
  if (kind === 'Refund') {
    status = await verifiedRefundStatus(row, token, businessEnv);
  } else {
    const data = await fetchOutflow(kind, providerId, token, businessEnv);
    if (data.reference !== row.reference || !Number.isFinite(data.amount) || Math.abs(data.amount - row.amount) > 0.005 || String(data.destination_currency ?? data.currency ?? '').toUpperCase() !== row.currency) throw new Error('Provider transfer does not match reservation');
    status = String(data.status).toLowerCase();
  }
  if (['successful', 'succeeded', 'completed'].includes(status)) {
    if (kind === 'Payout') await settlePayout(client, row.id, 'SYSTEM:PROVIDER_REFRESH');
    else if (row.status !== 'SUCCESSFUL') await moneyUpdate(client, 'Refund', { id: row.id, status: 'SUCCESSFUL', lastUpdatedBy: 'SYSTEM:PROVIDER_REFRESH' }, { status: { eq: row.status } });
  } else if (status === 'failed') await settleMoneyFailure(client, kind, row.id, 'FAILED', 'Provider-verified failure', 'SYSTEM:PROVIDER_REFRESH');
}

/** Marks a transfer handed to the provider whose id is not known yet. */
export const REQUESTED_PREFIX = 'requested_';

/**
 * The provider's id for a payout. A pending payout can be at the provider with no id on record: the answer was lost,
 * or saving the id failed after the provider took it. It is found by the reference it was sent with and its id saved,
 * so it settles like any other. Nothing here ever sends a transfer. An insurance payout not yet handed to the bank
 * has nothing to find.
 */
async function transferIdOf(client: any, row: any, token: string, businessEnv: string): Promise<string | null> {
  const id = typeof row.flutterwaveId === 'string' ? row.flutterwaveId : '';
  if (id && !id.startsWith(REQUESTED_PREFIX)) return id;
  if (row.status !== 'PENDING' || !row.reference || (!id && isInsurancePayout(row))) return null;
  const found = (await listTransfersByReference(row.reference, token, businessEnv)).filter((t: any) => t?.reference === row.reference && t?.id != null);
  if (found.length > 1) throw new Error('Ambiguous transfer reference');
  if (!found.length) return null; // not at the provider (yet): left pending, and a stuck payout gets a staff case
  const providerId = String(found[0].id);
  await moneyUpdate(client, 'Payout', { id: row.id, flutterwaveId: providerId }, { status: { eq: 'PENDING' },
    or: [{ flutterwaveId: { attributeExists: false } }, { flutterwaveId: { attributeType: '_null' } }, { flutterwaveId: { beginsWith: REQUESTED_PREFIX } }] });
  return providerId;
}
