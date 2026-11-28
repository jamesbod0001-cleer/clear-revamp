import { awardCashback } from '../shared/referral-money';
import { waivedFeeRefund } from '../shared/rules';
import { flagFundingReview as flagLatePayment, flagRejectedFunding } from '../shared/collection-refresh';
import { createActivityRecord } from '../shared/activity.utils';
import { formatCurrency } from '../shared/currency.utils';
import { settleWithdrawal } from '../shared/referral-money';
import { generateClient } from 'aws-amplify/data';
import type { Schema } from '../../data/resource';
import { listAll } from '../shared/list-all';
import { settleFunding, settleMoneyFailure, settlePayout, moneyRecord, moneyUpdate } from '../shared/payment-settlement';
const client = generateClient<Schema>();
export async function getAgreement(id: string) { return moneyRecord(client, 'Agreement', id); }
export async function findTransactionByRef(reference: string) {
  if (typeof reference !== 'string' || !reference) throw new Error('Invalid charge reference');
  const rows = await listAll<any>(nextToken => client.models.Transaction.list({ filter: { reference: { eq: reference } }, nextToken }));
  if (rows.length > 1) throw new Error('Ambiguous charge reference');
  return rows[0];
}
export async function updatePaymentSuccess(transactionId: string, _agreementId: string, _nextStatus: string, _disbursementType: string, gatewayFee?: number | null, chargeId?: string) {
  if (!chargeId) throw new Error('Missing charge ID');
  const result = await settleFunding(client, transactionId, chargeId, gatewayFee);
  if (result.late) await flagLatePayment(client, result.agreement, await moneyRecord(client, 'Transaction', transactionId));
}
export const flagRejectedCharge = (agreement: any, charge: any, reason: string) => flagRejectedFunding(client, agreement, charge, reason);
export const updateTransactionFailed = (id: string) => settleMoneyFailure(client, 'Transaction', id, 'FAILED');
export const updateTransactionCancelled = (id: string) => settleMoneyFailure(client, 'Transaction', id, 'CANCELLED');
export async function findPayoutByRef(reference: string) {
  if (typeof reference !== 'string' || !reference) throw new Error('Invalid transfer reference');
  const rows = await listAll<any>(nextToken => client.models.Payout.list({ filter: { reference: { eq: reference } }, nextToken }));
  if (rows.length > 1) throw new Error('Ambiguous payout reference');
  return rows[0];
}
export const updatePayoutSuccess = (id: string, _agreementId: string, _milestoneId?: string | null) => settlePayout(client, id);
export const updatePayoutFailed = (id: string, reason: string) => settleMoneyFailure(client, 'Payout', id, 'FAILED', reason);
/** Never guess among partial refunds sharing a charge. A matching amount permits the create-response race. */
export async function findRefundByFlwIdOrChargeId(id?: string, chargeId?: string, amount?: number) {
  if (!id) throw new Error('Refund event has no provider ID');
  const exact = await listAll<any>(nextToken => client.models.Refund.list({ filter: { flutterwaveRefundId: { eq: String(id) } }, nextToken }));
  if (exact.length > 1) throw new Error('Ambiguous provider refund ID');
  if (exact[0]) {
    if (chargeId && exact[0].chargeId !== chargeId) throw new Error('Refund charge mismatch');
    if (amount !== undefined && (!Number.isFinite(amount) || Math.abs(exact[0].amount - amount) > 0.005)) throw new Error('Refund amount mismatch');
    return exact[0];
  }
  if (!chargeId || !Number.isFinite(amount)) return null;
  const candidates = await listAll<any>(nextToken => client.models.Refund.list({ filter: { chargeId: { eq: chargeId }, status: { eq: 'PENDING' } }, nextToken }));
  const matching = candidates.filter(r => !r.flutterwaveRefundId && Math.abs(r.amount - amount!) < 0.005);
  if (matching.length !== 1) return null;
  await moneyUpdate(client, 'Refund', { id: matching[0].id, flutterwaveRefundId: String(id) }, { status: { eq: 'PENDING' }, or: [{ flutterwaveRefundId: { attributeExists: false } }, { flutterwaveRefundId: { attributeType: '_null' } }] });
  return matching[0];
}
export async function updateRefundSuccess(id: string) {
  const r = await moneyRecord(client, 'Refund', id);
  if (r.status !== 'SUCCESSFUL') {
    await moneyUpdate(client, 'Refund', { id, status: 'SUCCESSFUL' }, { status: { eq: r.status } });
    const a = await moneyRecord(client, 'Agreement', r.agreementId);
    try { await createActivityRecord(client, a.senderId ?? a.initiatorId, 'PAYMENT', 'Refund completed', 'Your refund has been processed to the original payment method.', a.id, formatCurrency(r.amount, r.currency), a.description); } catch { /* notification cannot reverse settlement */ }
  }
}
export const updateRefundFailed = (id: string, reason: string) => settleMoneyFailure(client, 'Refund', id, 'FAILED', reason);
export async function settleReferralTransfer(data: any) {
    if (typeof data?.reference !== 'string' || !data.reference.startsWith('REF-')) return false;
    const rows = await listAll((nextToken) => client.models.ReferralWithdrawal.referralWithdrawalByReference({ reference: data.reference }, { nextToken }));
    const w = rows.length === 1 ? rows[0] : null;
    if (!w) return false;
    if ((w.flutterwaveId && w.flutterwaveId !== data.id) || !Number.isFinite(data.amount) || Math.abs(data.amount - w.amount) > 0.005 || String(data.destination_currency ?? data.currency ?? '').toUpperCase() !== 'NGN') throw new Error('REFERRAL_TRANSFER_MISMATCH');
    const status = String(data.status).toUpperCase();
    if (['SUCCESSFUL', 'SUCCEEDED', 'COMPLETED', 'FAILED'].includes(status)) {
        await settleWithdrawal(client, w, status !== 'FAILED');
    }
    return true;
}

/**
 * A fee-free deal must cost the buyer nothing extra. Card checkout already charges only the deal amount, but a bank
 * transfer can carry the provider's fee on top. Whatever the buyer paid above the deal amount comes back to their
 * withdrawable balance, once per agreement (retries are idempotent), and never more than a plausible fee.
 */
export async function refundWaivedFee(agreement: any, paidAmount: unknown): Promise<number> {
    if (!agreement?.feeWaived || !agreement.senderId) return 0;
    const amount = waivedFeeRefund(agreement, paidAmount);
    if (amount <= 0) return 0;
    const credited = await awardCashback(client, {
        id: `FEEBACK-${agreement.id}`, userId: agreement.senderId, agreementId: agreement.id, amount, level: 'PROMO',
        participants: [agreement.senderId], createdAt: new Date().toISOString(),
    });
    if (credited) {
        await createActivityRecord(client, agreement.senderId, 'PAYMENT', 'Fee refunded',
            `${formatCurrency(amount, agreement.currency ?? 'NGN')} payment fee refunded for your fee-free deal. Withdraw it from Referrals.`, agreement.id);
    }
    return credited ? amount : 0;
}
