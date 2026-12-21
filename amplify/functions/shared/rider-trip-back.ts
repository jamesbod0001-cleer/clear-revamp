import { RULES, deliveryFeeOf, itemAmountOf } from './rules';
import { toKobo } from './money';
import { canTransition } from './agreement-state';
import { updateAgreementIf } from './conditional-update';
import { createActivityRecord } from './activity.utils';

/**
 * The trip back, for a seller's own rider (CEO, 21 Dec 2026). The rider couldn't deliver because the buyer didn't pick
 * up, Cleer called the buyer too, nobody called back, and the parcel is back with the seller. The deal then settles at
 * once through the payout step's partial settlement: the seller is paid the trip back from the held money and the
 * buyer is refunded the rest. The rider who did the trip is paid on their own rider fee as before (rider-payments.ts).
 * A buyer who refused it in person, a wrong address or a problem with the item still goes to staff (as the prototype).
 */
export const UNREACHABLE_REASON = 'Buyer not picking up';
export const WRONG_ADDRESS_REASON = 'Wrong address';
/** Kept as an ADMIN_NOTE delivery event, so the proof chain shows Cleer called before anyone is charged. */
export const CLEER_CALLED_NOTE = 'Cleer called the buyer';
const SETTLE_FROM = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'];

type Ev = { type: string; note?: string | null; occurredAt?: string | null; createdAt?: string | null };
const t = (e: Ev) => Date.parse(e.occurredAt ?? e.createdAt ?? '') || 0;

/** The buyer didn't pick up, Cleer called them, and the rider never went again after that. */
export function tripBackDue(events: Ev[]): boolean {
  const sorted = [...events].sort((a, b) => t(a) - t(b));
  const failed = sorted.filter(e => e.type === 'NOT_DELIVERED').at(-1);
  if (!failed || ![UNREACHABLE_REASON, WRONG_ADDRESS_REASON].includes(String(failed.note))) return false;
  const after = sorted.filter(e => t(e) >= t(failed));
  // The buyer gave a wrong address: theirs to pay for, with no call needed (CEO, 21 Dec 2026), unless the rider went again.
  if (failed.note === WRONG_ADDRESS_REASON) return !after.some(e => e.type === 'OUT_FOR_DELIVERY');
  return after.some(e => e.type === 'ADMIN_NOTE' && e.note === CLEER_CALLED_NOTE) && !after.some(e => e.type === 'OUT_FOR_DELIVERY');
}

/** The trip back: the delivery fee on the deal, or else the rider fee the seller paid, never more than the item price. */
export function tripBackAmount(a: any, riderFee = 0): number {
  const fee = deliveryFeeOf(a) || (Number.isFinite(riderFee) && riderFee > 0 ? riderFee : 0);
  return Math.max(0, Math.min(fee, itemAmountOf(a)));
}

export const tripBackReason = (amount: number) => `TRIPBACK:${toKobo(amount)}`;
/** The seller's trip-back money (naira) in a TRIPBACK settlement, or null for any other deal. */
export function tripBackOf(statusReason?: string | null): number | null {
  const m = /^TRIPBACK:(\d{1,12})$/.exec(statusReason ?? '');
  return m && Number(m[1]) > 0 ? Number(m[1]) / 100 : null;
}

/**
 * Called when the parcel is back with the seller. Returns the trip-back amount when the deal was moved to settle,
 * or null when the rule doesn't apply (the case then stays with staff, as before).
 */
export async function settleTripBack(client: any, a: any, shipment: any, events: Ev[], actor: string, riderFee = 0): Promise<number | null> {
  if (!RULES.deliveryReturns.riderTripBack || shipment?.method !== 'RIDER' || !a || !SETTLE_FROM.includes(a.status)) return null;
  if (a.activeDisputeId || a.payoutHold || a.settlementRevision || a.disbursementType === 'MILESTONES') return null;
  if (a.autoReleaseBlocked === true && a.autoReleaseBlockReason !== 'DELIVERY_FAILED') return null;
  if (!tripBackDue(events)) return null;
  const amount = tripBackAmount(a, riderFee);
  if (!(amount > 0) || !canTransition(a.status, 'PROCESSING_RELEASE')) return null;
  const now = new Date().toISOString();
  const same = (field: string) => a[field] == null ? { or: [{ [field]: { attributeExists: false } }, { [field]: { attributeType: '_null' } }] } : { [field]: { eq: a[field] } };
  const moved = await updateAgreementIf(client, {
    id: a.id, status: 'PROCESSING_RELEASE', statusReason: tripBackReason(amount), releaseEligibleAt: now, cancelledAt: now,
    autoReleaseBlocked: false, autoReleaseBlockReason: null, lastUpdatedBy: actor,
  }, { and: [{ status: { eq: a.status } }, ...['autoReleaseBlocked', 'autoReleaseBlockReason', 'payoutHold', 'activeDisputeId', 'settlementRevision'].map(same)] });
  if (!moved) return null;
  const money = `₦${amount.toLocaleString('en-NG', { maximumFractionDigits: 2 })}`;
  const wrongAddress = [...events].sort((x, y) => t(x) - t(y)).filter(e => e.type === 'NOT_DELIVERED').at(-1)?.note === WRONG_ADDRESS_REASON;
  if (a.senderId) await createActivityRecord(client, a.senderId, 'PAYMENT', 'Deal closed: the parcel went back',
    `${wrongAddress ? 'The delivery address was wrong' : 'The rider couldn’t reach you and nobody called back after Cleer called'}, so the parcel went back to the seller. ${money} pays for the trip back; the rest of your money is coming back to you.`, a.id).catch(() => undefined);
  if (a.recipientId) await createActivityRecord(client, a.recipientId, 'PAYMENT', 'You’re paid for the trip back',
    `${wrongAddress ? 'The buyer’s address was wrong' : 'The buyer didn’t answer the rider or Cleer'}. ${money} for the trip back is on its way to you, and the buyer is refunded the rest.`, a.id).catch(() => undefined);
  return amount;
}
