import { listChargesByReference } from './flutterwave.client';
import { createActivityRecord } from './activity.utils';
import { createFundingDeps } from './funding-deps';
import { evaluateCharge } from './funding-check';
import { foreignCardFundingTarget, fundingTarget } from './level-perks';
import { moneyRecord, settleFunding, settleMoneyFailure } from './payment-settlement';

/** Polling and reconciliation have the same authority as a webhook: provider-verified facts only. */
export async function refreshCollection(client: any, txId: string, token: string, businessEnv: string) {
  const tx = await moneyRecord(client, 'Transaction', txId);
  const a = await moneyRecord(client, 'Agreement', tx.agreementId);
  const deps = createFundingDeps(client, token, businessEnv);
  const charges = tx.flutterwaveId.startsWith('requested_') ? await listChargesByReference(tx.reference, token, businessEnv) : tx.flutterwaveId.startsWith('van_')
    ? await deps.listVirtualAccountCharges(tx.flutterwaveId)
    : [await deps.fetchCharge(tx.flutterwaveId)];
  const charge = charges.find((c: any) => c && evaluateCharge(c, a, tx.reference, fundingTarget(a), foreignCardFundingTarget(a)).ok);
  // Collected but unusable money (short or wrong currency) for this payment's reference still needs a refund.
  if (!charge) for (const c of charges) {
    const check = c ? evaluateCharge(c, a, tx.reference, fundingTarget(a), foreignCardFundingTarget(a)) : null;
    if (check && !check.ok && ['UNDERPAID', 'FOREIGN_CARD_UNDERPAID', 'CURRENCY_MISMATCH'].includes(check.reason)) await flagRejectedFunding(client, a, c, check.reason);
  }
  if (charge?.id) {
    const claims = await deps.listTransactionsByChargeId(charge.id);
    if (claims.some(c => c.agreementId !== a.id)) throw new Error('CHARGE_REUSED');
    const settled = await settleFunding(client, tx.id, charge.id, undefined, 'SYSTEM:COLLECTION_REFRESH');
    if (settled.late) await flagFundingReview(client, settled.agreement, tx);
    return;
  }
  // An empty virtual account or an underpayment is not an authorization to erase a later deposit.
  if (!tx.flutterwaveId.startsWith('van_') && charges[0]?.reference === tx.reference) {
    const status = String(charges[0]?.status).toLowerCase();
    if (status === 'failed' || status === 'voided') await settleMoneyFailure(client, 'Transaction', tx.id, status === 'failed' ? 'FAILED' : 'CANCELLED', undefined, 'SYSTEM:COLLECTION_REFRESH');
  }
}

export async function flagFundingReview(client: any, a: any, tx: any) {
  await moneyReview(client, `LATE-PAYMENT-${tx.id}`, a, `Payment arrived while agreement was ${a.status}`,
    'Reconcile all collected charges and refund the late or duplicate payment through the provider. Do not reopen the agreement.',
    'Your payment arrived after this agreement closed, so it wasn’t used. Cleer will refund it to your payment method.');
}

/** Money the provider collected that can't fund the agreement (short, wrong currency, wrong reference): refund, never fund. */
export async function flagRejectedFunding(client: any, a: any, charge: any, reason: string) {
  if (!charge?.id) return;
  await moneyReview(client, `FUNDING-REJECTED-${charge.id}`, a, `Collected charge ${charge.id} rejected: ${reason} (${charge.amount ?? '?'} ${charge.currency ?? ''})`,
    'Confirm the charge with the provider and refund it in full. Do not mark the agreement funded.',
    reason === 'FOREIGN_CARD_UNDERPAID' ? 'This card was issued outside Nigeria, which costs more to process. Your payment will be refunded. Pay again and choose “card from outside Nigeria”.'
      : reason === 'UNDERPAID' ? 'We received less than the agreed amount, so the agreement isn’t funded. Cleer will refund what you paid; then pay the exact amount.' : 'We received a payment we couldn’t match to this agreement. Cleer will refund it to your payment method.');
}

/** One staff case per money event, and one message to the payer the first time it's raised. */
async function moneyReview(client: any, id: string, a: any, summary: string, suggestedAction: string, buyerText: string) {
  const old = await client.models.ExceptionCase.get({ id });
  if (old.errors?.length) throw new Error('Payment review lookup failed');
  if (old.data) return;
  const r = await client.models.ExceptionCase.create({ id, kind: 'OTHER', severity: 'HIGH', status: 'OPEN', agreementId: a.id, userId: a.senderId ?? a.initiatorId,
    summary, suggestedAction, createdAt: new Date().toISOString() });
  if (r.errors?.length) { const check = await client.models.ExceptionCase.get({ id }); if (check.errors?.length || !check.data) throw new Error('Payment review could not be saved'); return; }
  const payer = a.senderId ?? a.initiatorId;
  if (payer) { try { await createActivityRecord(client, payer, 'PAYMENT', 'Payment needs a refund', buyerText, a.id, undefined, a.description); } catch { /* the staff case already exists */ } }
}
