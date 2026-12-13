import { payoutSendCost } from './rules';
import { listPayouts } from './funding-deps';

/**
 * Courier insurance payout. When a courier loses a parcel the buyer is refunded from the escrow (cancel reason
 * PARCEL_LOST) and the courier's insurance settles the item's value with Cleer. That money then goes to the seller.
 *
 * Best practice for money that doesn't come from a buyer's payment:
 * - Maker-checker: one staff member records what the courier paid (amount and the courier's own settlement
 *   reference); a second must approve it before anything is sent (admin-action, DUAL_APPROVAL).
 * - Capped at the item's value: never more than the seller lost.
 * - Once per deal: the payout row's id is INSURE-<deal>, so a repeat or a race can't pay twice, and the bank is given
 *   the same id as its idempotency key on every try.
 * - Its own ledger: the row is filed under the INSURANCE ledger, not under the deal, so the deal's own check of money
 *   in against money out (charged = payouts + refunds) is untouched, and these are reconciled against the couriers'
 *   settlements instead.
 * - The bank's transfer charge comes out of it, as on every payout.
 */
export const INSURANCE_LEDGER = 'INSURANCE';
export const insurancePayoutId = (agreementId: string) => `INSURE-${agreementId}`;
export const isInsurancePayout = (p: { id?: string | null; agreementId?: string | null } | null | undefined) =>
  !!p && (String(p.id ?? '').startsWith('INSURE-') || p.agreementId === INSURANCE_LEDGER);

type Row = Record<string, any>;

/** The item's value: what the deal held, less any delivery fee. The insurance pays the seller for the item only. */
export const itemValue = (a: Row) => Math.round((Number(a.amount ?? 0) - Number(a.deliveryFee ?? 0)) * 100) / 100;

/** Why this claim can't be paid, in staff words; null when it can. */
export function insuranceClaimProblem(a: Row | null | undefined, amount: unknown, courierReference: unknown): string | null {
  if (!a) return 'We could not find that deal.';
  if (a.cancelReason !== 'PARCEL_LOST') return 'Only a deal cancelled because the courier lost the parcel can get an insurance payout.';
  const n = Number(amount);
  if (!Number.isFinite(n) || n <= 0) return 'Enter the amount the courier paid.';
  if (Math.round(n * 100) > Math.round(itemValue(a) * 100)) return `That is more than the item’s value (₦${itemValue(a).toLocaleString('en-NG')}).`;
  const ref = String(courierReference ?? '').trim();
  if (!/^[A-Za-z0-9][A-Za-z0-9 ._/-]{2,59}$/.test(ref)) return 'Enter the courier’s settlement reference (3 to 60 letters or numbers).';
  if (!a.recipientId || !a.recipientAccountNumber || a.recipientAccountNumber === 'PENDING' || !a.recipientBankCode) return 'The seller has no payout account on this deal.';
  if (!(n > payoutSendCost(n))) return 'That amount doesn’t cover the bank transfer charge.';
  return null;
}

/** Records the approved payout, ready to send. Throws ALREADY_PAID when this deal already has one. */
export async function queueInsurancePayout(client: any, a: Row, amount: number, courierReference: string, staffId: string) {
  const problem = insuranceClaimProblem(a, amount, courierReference);
  if (problem) throw new Error(`INVALID_CLAIM|${problem}`);
  const id = insurancePayoutId(a.id);
  const { data: before } = await client.models.Payout.get({ id });
  if (before) throw new Error('ALREADY_PAID|This deal has already had an insurance payout.');
  const gross = Math.round(Number(amount) * 100) / 100;
  const sendCost = payoutSendCost(gross);
  const row = {
    id, reference: id, agreementId: INSURANCE_LEDGER, payeeId: a.recipientId, participants: [a.recipientId],
    amount: Math.round((gross - sendCost) * 100) / 100, fee: sendCost, currency: a.currency ?? 'NGN', status: 'PENDING',
    recipientAccountNumber: a.recipientAccountNumber, recipientBankCode: a.recipientBankCode,
    narration: `Cleer insurance ${a.shortCode ?? ''}`.trim(), failureReason: null,
    // Who recorded and approved it is in the admin audit log; the courier's reference is kept with the payout.
    lastUpdatedBy: `${staffId}|courier-ref:${String(courierReference).trim()}`.slice(0, 120),
  };
  const { data, errors } = await client.models.Payout.create(row);
  if (errors?.length || !data) {
    const { data: raced } = await client.models.Payout.get({ id });
    if (raced) throw new Error('ALREADY_PAID|This deal has already had an insurance payout.');
    throw new Error('SAVE_FAILED|The payout could not be saved. Try again.');
  }
  return data;
}

/** Insurance payouts approved and not yet handed to the bank. */
export async function insurancePayoutsToSend(client: any): Promise<Row[]> {
  const rows = await listPayouts(client, INSURANCE_LEDGER);
  return rows.filter(p => p.status === 'PENDING' && !p.flutterwaveId);
}
