import { fetchV3Refund, V3_PREFIX } from './flutterwave-v3';
import { getBaseUrl } from './flutterwave.client';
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
  const providerId = kind === 'Payout' ? row.flutterwaveId : row.flutterwaveRefundId;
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
