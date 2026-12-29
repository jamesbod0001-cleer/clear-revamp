import { createHash } from 'node:crypto';
import { listAll } from './list-all';
import { moneyRecord, moneyUpdate } from './payment-settlement';
import { gatewayFeeFor } from './rules';
import { collectTotal } from './level-perks';
import { EXPIRED_CHECKOUT_ACTOR } from './checkout-attempt-policy';

/** Persist intent before the provider can collect. The reference also recovers a lost response. */
export async function beginCollection(client: any, sub: string, endpoint: string, body: any, businessEnv: string) {
  const a = await moneyRecord(client, 'Agreement', body.meta.cleer_agreement_id);
  const id = `COL-${createHash('sha256').update(`${businessEnv}:${body.reference}`).digest('hex')}`;
  const old = await client.models.Transaction.get({ id });
  if (old.errors?.length) throw new Error('Payment intent lookup failed');
  if (old.data) {
    if (old.data.agreementId !== a.id || old.data.owner !== sub) throw new Error('Payment reference already bound');
    if (old.data.lastUpdatedBy === EXPIRED_CHECKOUT_ACTOR) throw new Error('CHECKOUT_EXPIRED|Start a new payment to use the updated delivery details.');
    return old.data;
  }
  const input = { id, agreementId: a.id, owner: sub, reference: body.reference, flutterwaveId: `requested_${body.reference}`,
    amount: collectTotal(a), currency: a.currency, cleerFee: 0, gatewayFee: gatewayFeeFor(a.amount), status: 'PENDING', lastUpdatedBy: sub,
    paymentMethodType: endpoint === '/virtual-accounts' ? 'BANK_TRANSFER' : 'USSD', flutterwavePaymentMethodId: body.payment_method_id };
  const r = await client.models.Transaction.create(input);
  if (!r.errors?.length && r.data) return r.data;
  const retry = await client.models.Transaction.get({ id });
  if (retry.errors?.length || !retry.data || retry.data.agreementId !== a.id || retry.data.owner !== sub) {
    // The database's own reason goes to the server log (the proxy returns a generic message to the app).
    const why = [...(r.errors ?? []), ...(retry.errors ?? [])].map((e: any) => `${e.errorType ?? 'Error'}: ${String(e.message ?? '').slice(0, 300)}`).join(' | ');
    throw new Error(`Payment intent could not be saved${why ? ` (${why})` : retry.data ? ' (existing intent belongs to another deal or user)' : ' (create returned no data)'}`);
  };
  return retry.data;
}
export async function bindCollectionResponse(client: any, intentId: string, providerId: unknown) {
  if (typeof providerId !== 'string' || !/^[A-Za-z0-9_-]{1,150}$/.test(providerId)) throw new Error('Payment response has no provider ID; confirmation pending');
  const row = await moneyRecord(client, 'Transaction', intentId);
  if (row.status === 'PENDING') await moneyUpdate(client, 'Transaction', { id: row.id, flutterwaveId: providerId, ...(providerId.startsWith('van_') ? { virtualAccountId: providerId } : {}) }, { status: { eq: 'PENDING' } });
}
export async function ownTransactionByReference(client: any, reference: string, agreementId: string, sub: string) {
  const rows = await listAll<any>(nextToken => client.models.Transaction.transactionsByReference({ reference: reference }, { nextToken }));
  if (!rows.length) return null;
  if (rows.length !== 1 || rows[0].agreementId !== agreementId || rows[0].owner !== sub) throw new Error('Payment reference is already bound');
  return rows[0];
}
