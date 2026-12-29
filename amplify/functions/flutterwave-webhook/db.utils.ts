import { expectedCollection, flagFundingIssues as flagIssues, flagFundingReview as flagLatePayment, flagRejectedFunding } from '../shared/collection-refresh';
import { createActivityRecord } from '../shared/activity.utils';
import { formatCurrency } from '../shared/currency.utils';
import { settleWithdrawal } from '../shared/referral-money';
import { findChargebackTransaction, openChargeback as openChargebackCase } from '../shared/chargeback';
import { payoutSendCost } from '../shared/rules';
import { generateClient } from 'aws-amplify/data';
import type { Schema } from '../../data/resource';
import { listAll } from '../shared/list-all';
import { saveCardAfterVerifiedCharge } from '../shared/saved-card-vault';
import { settleFunding, settleMoneyFailure, settlePayout, moneyRecord, moneyUpdate } from '../shared/payment-settlement';
const client = generateClient<Schema>();
export async function getAgreement(id: string) { return moneyRecord(client, 'Agreement', id); }
export async function findTransactionByRef(reference: string) {
  if (typeof reference !== 'string' || !reference) throw new Error('Invalid charge reference');
  const rows = await listAll<any>(nextToken => client.models.Transaction.transactionsByReference({ reference: reference }, { nextToken }));
  if (rows.length > 1) throw new Error('Ambiguous charge reference');
  return rows[0];
}
export async function updatePaymentSuccess(transactionId: string, _agreementId: string, _nextStatus: string, _disbursementType: string, gatewayFee?: number | null, chargeId?: string) {
  if (!chargeId) throw new Error('Missing charge ID');
  const result = await settleFunding(client, transactionId, chargeId, gatewayFee);
  if (result.late) await flagLatePayment(client, result.agreement, await moneyRecord(client, 'Transaction', transactionId));
  return result;
}
/** Extra money or a payer in another name on a charge that funded the deal (shared/payment-issue.ts). Never throws. */
export const flagFundingIssues = (fundedAgreement: any, unpaidAgreement: any, charge: any, tx: any) =>
  flagIssues(client, fundedAgreement, charge,
    expectedCollection({ ...unpaidAgreement, status: 'AWAITING_FUNDING' }, charge, tx));
/** Keeps the card if the buyer asked, after the payment was verified and settled (shared/saved-cards.ts). Never throws. */
export const saveCardIfAsked = (transactionId: string, chargeId: string) => saveCardAfterVerifiedCharge(client, transactionId, chargeId);
export const flagRejectedCharge = (agreement: any, charge: any, reason: string) => flagRejectedFunding(client, agreement, charge, reason);
/** The payment and deal a chargeback event is about, or null when it cannot be tied to one (never a guess). */
export async function findChargebackDeal(data: any, isV3Event: boolean) {
  const transaction = await findChargebackTransaction(client, data, isV3Event);
  if (!transaction) return null;
  const { data: agreement } = await client.models.Agreement.get({ id: transaction.agreementId });
  return agreement ? { transaction, agreement } : null;
}
export const openChargeback = (transaction: any, agreement: any, data: any, verified = true) => openChargebackCase(client, transaction, agreement, data, 'FLUTTERWAVE_WEBHOOK', { verified });
export const updateTransactionFailed = (id: string) => settleMoneyFailure(client, 'Transaction', id, 'FAILED', undefined, 'FLUTTERWAVE_WEBHOOK');
export const updateTransactionCancelled = (id: string) => settleMoneyFailure(client, 'Transaction', id, 'CANCELLED', undefined, 'FLUTTERWAVE_WEBHOOK');
export async function findPayoutByRef(reference: string) {
  if (typeof reference !== 'string' || !reference) throw new Error('Invalid transfer reference');
  const rows = await listAll<any>(nextToken => client.models.Payout.payoutsByReference({ reference: reference }, { nextToken }));
  if (rows.length > 1) throw new Error('Ambiguous payout reference');
  return rows[0];
}
export const updatePayoutSuccess = (id: string, _agreementId: string, _milestoneId?: string | null) => settlePayout(client, id);
export const updatePayoutFailed = (id: string, reason: string) => settleMoneyFailure(client, 'Payout', id, 'FAILED', reason, 'FLUTTERWAVE_WEBHOOK');
/** Never guess among partial refunds sharing a charge. A matching amount permits the create-response race. */
export async function findRefundByFlwIdOrChargeId(id?: string, chargeId?: string, amount?: number) {
  if (!id) throw new Error('Refund event has no provider ID');
  const exact = await listAll<any>(nextToken => client.models.Refund.refundsByFlutterwaveRefundId({ flutterwaveRefundId: String(id) }, { nextToken }));
  if (exact.length > 1) throw new Error('Ambiguous provider refund ID');
  if (exact[0]) {
    if (chargeId && exact[0].chargeId !== chargeId) throw new Error('Refund charge mismatch');
    if (amount !== undefined && (!Number.isFinite(amount) || Math.abs(exact[0].amount - amount) > 0.005)) throw new Error('Refund amount mismatch');
    return exact[0];
  }
  if (!chargeId || !Number.isFinite(amount)) return null;
  const candidates = await listAll<any>(nextToken => client.models.Refund.refundsByCharge({ chargeId: chargeId }, { filter: { status: { eq: 'PENDING' } }, nextToken }));
  const matching = candidates.filter(r => !r.flutterwaveRefundId && Math.abs(r.amount - amount!) < 0.005);
  if (matching.length !== 1) return null;
  await moneyUpdate(client, 'Refund', { id: matching[0].id, flutterwaveRefundId: String(id) }, { status: { eq: 'PENDING' }, or: [{ flutterwaveRefundId: { attributeExists: false } }, { flutterwaveRefundId: { attributeType: '_null' } }] });
  return matching[0];
}
export async function updateRefundSuccess(id: string) {
  const r = await moneyRecord(client, 'Refund', id);
  if (r.status !== 'SUCCESSFUL') {
    await moneyUpdate(client, 'Refund', { id, status: 'SUCCESSFUL', lastUpdatedBy: 'FLUTTERWAVE_WEBHOOK' }, { status: { eq: r.status } });
    const a = await moneyRecord(client, 'Agreement', r.agreementId);
    try { await createActivityRecord(client, a.senderId ?? a.initiatorId, 'PAYMENT', 'Refund completed', 'Your refund has been processed to the original payment method.', a.id, formatCurrency(r.amount, r.currency), a.description); } catch { /* notification cannot reverse settlement */ }
  }
}
export const updateRefundFailed = (id: string, reason: string) => settleMoneyFailure(client, 'Refund', id, 'FAILED', reason, 'FLUTTERWAVE_WEBHOOK');
/**
 * What a rewards withdrawal may have sent: the amount that left the balance less the bank transfer charge. One sent
 * before the charge existed went out in full, so that still settles.
 */
const referralTransferAmounts = (amount: number) => [Math.round((amount - payoutSendCost(amount)) * 100) / 100, amount];
export async function settleReferralTransfer(data: any) {
    if (typeof data?.reference !== 'string' || !data.reference.startsWith('REF-')) return false;
    const rows = await listAll((nextToken) => client.models.ReferralWithdrawal.referralWithdrawalByReference({ reference: data.reference }, { nextToken }));
    const w = rows.length === 1 ? rows[0] : null;
    if (!w) return false;
    if ((w.flutterwaveId && w.flutterwaveId !== data.id) || !Number.isFinite(data.amount) || !referralTransferAmounts(w.amount).some(sent => Math.abs(data.amount - sent) <= 0.005) || String(data.destination_currency ?? data.currency ?? '').toUpperCase() !== 'NGN') throw new Error('REFERRAL_TRANSFER_MISMATCH');
    const status = String(data.status).toUpperCase();
    if (['SUCCESSFUL', 'SUCCEEDED', 'COMPLETED', 'FAILED'].includes(status)) {
        await settleWithdrawal(client, w, status !== 'FAILED');
    }
    return true;
}

