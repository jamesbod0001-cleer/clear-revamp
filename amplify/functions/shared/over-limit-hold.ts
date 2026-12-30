import { assertWithinLimit, dayRowId, describeLimit, lagosDay, LimitExceededError, limitOverage, OVER_LIMIT_HOLD, overLimitRowId, withDayUse } from './limits';
import { itemAmountOf } from './rules';
import { dynamoVolumeStore, type VolumeStore } from './volume-reservations';
import { updateAgreementIf } from './conditional-update';
import { createActivityRecord } from './activity.utils';
import { writeAudit } from './admin-audit';

/**
 * Edge-Limit-Mid "accept anyway". A deal would take the seller over their daily limit (limits.ts). They may still
 * accept it; the buyer pays as usual, and the deal's WHOLE payout waits until the part that was over has been counted
 * within a day's limit (the next Lagos day, or sooner if the limit goes up). The payout engine pays a deal in one
 * transfer and holds only a whole payout (payoutHold), so the part within the limit is not paid out early.
 *
 * Money and the limit:
 *  - At acceptance the server works out the part over from the seller's own limit (never from the app) and writes an
 *    OVERLIMIT VolumeLedger row (server-only). That is the only thing "accept anyway" changes.
 *  - When the buyer pays (volume-reservations.ts), the seller holds the price less that part against today's
 *    allowance; the buyer's own limit is checked as usual.
 *  - Before paying out (process-payouts), the carried part is counted against the current day's allowance, in the same
 *    DynamoDB transaction as that day's use, as far as it fits. Until all of it is counted the payout is held
 *    (payoutHold, reason OVER_LIMIT) and a staff case is open. So no day's money paid to the seller ever passes the
 *    limit, and nothing paid out is uncounted.
 *  - Staff may release it from the case (Resolved): the rest is then counted to the seller's record without a day.
 *  - Counting is conditional on the row as read, so it happens once; every step is audit-logged.
 */

const iso = () => new Date().toISOString();
const round2 = (n: number) => Math.round(n * 100) / 100;
const naira = (n: number) => `₦${n.toLocaleString('en-NG', { maximumFractionDigits: 2 })}`;
export const overLimitCaseId = (agreementId: string) => `over-limit-${agreementId}`;

type Limit = ReturnType<typeof describeLimit>;
type Deal = { id: string; amount: number; deliveryFee?: number | null; disbursementType?: string | null; [k: string]: any };

/**
 * Whether the seller may accept anyway, and the split, from their limit as the server reads it. Not for deals paid in
 * stages (each stage pays out on its own), not where the limit is nothing (ID required before any deal), and only
 * when the part over is at most one day's limit, so it can be counted by the next day.
 */
export function overLimitOffer(d: Pick<Limit, 'tier' | 'limit' | 'remaining'>, amount: number, deal: { disbursementType?: string | null }) {
  const o = limitOverage(d, amount);
  return { ...o, allowed: o.overBy > 0 && d.limit > 0 && o.overBy <= d.limit && deal.disbursementType !== 'MILESTONES' };
}

/**
 * The seller's limit check when accepting. Within the limit: null. Over it without asking to accept anyway, or when
 * accepting anyway is not allowed: the usual LIMIT_EXCEEDED. Over it and allowed: what will be carried, to record
 * (recordOverLimitAcceptance) once the acceptance itself has been saved.
 */
export async function checkSellerLimit(client: any, sellerId: string, deal: Deal, acceptOverLimit: boolean) {
  const amount = itemAmountOf(deal as any);
  try {
    await assertWithinLimit(client, sellerId, amount);
    return null;
  } catch (e) {
    if (!(e instanceof LimitExceededError) || !acceptOverLimit) throw e;
    const { data: user } = await client.models.User.get({ id: sellerId });
    const d = describeLimit(await withDayUse(client, user));
    const offer = overLimitOffer(d, amount, deal);
    if (!offer.allowed) throw e;
    return { ...offer, tier: d.tier, limit: d.limit, remaining: d.remaining };
  }
}

/** Writes the carried part once (a repeat changes nothing) and logs who accepted what. */
export async function recordOverLimitAcceptance(client: any, sellerId: string, deal: Deal, o: NonNullable<Awaited<ReturnType<typeof checkSellerLimit>>>) {
  const id = overLimitRowId(deal.id, sellerId);
  if ((await client.models.VolumeLedger.get({ id })).data) return false;
  const made = await client.models.VolumeLedger.create({ id, userId: sellerId, agreementId: deal.id, amount: o.overBy, status: 'RESERVED', createdAt: iso() });
  if (made.errors?.length) {
    if ((await client.models.VolumeLedger.get({ id })).data) return false;
    const e = new Error('TRY_AGAIN|Your acceptance could not be saved. Please try again.'); e.name = 'TRY_AGAIN'; throw e;
  }
  await audit(client, sellerId, 'limit.acceptOverLimit', deal.id, { itemAmount: o.amount, withinLimit: o.fits, overBy: o.overBy, tier: o.tier, limit: o.limit, remaining: o.remaining });
  return true;
}

/** Written after each step: a failed write raises the AUDIT_WRITE_FAILED alarm and never undoes the step (admin-audit.ts). */
async function audit(client: any, actorId: string, action: string, agreementId: string, after: Record<string, unknown>) {
  await writeAudit(client, { actorId, action, targetType: 'Agreement', targetId: agreementId, after: JSON.stringify(after), createdAt: iso() });
}

/**
 * Counts what it can of a deal's carried part against today's allowance (all of it if staff released the hold).
 * NONE: the deal carries nothing. CLEAR: all of it is counted. WAITING: some is still over.
 */
export async function settleOverLimit(client: any, a: { id: string; recipientId?: string | null }, store: VolumeStore = client.volumeStore ?? dynamoVolumeStore, now = Date.now()): Promise<'NONE' | 'CLEAR' | 'WAITING'> {
  if (!a.recipientId) return 'NONE';
  const id = overLimitRowId(a.id, a.recipientId);
  for (let attempt = 0; attempt < 5; attempt++) {
    const carry = await store.getLedger(id);
    if (!carry) return 'NONE';
    if (carry.status !== 'RESERVED') return 'CLEAR';
    const left = round2(Math.max(0, Number(carry.amount)));
    const user = await store.getUser(a.recipientId);
    if (!user) return 'WAITING';
    const staff = (await client.models.ExceptionCase.get({ id: overLimitCaseId(a.id) })).data?.status === 'RESOLVED';
    const day = lagosDay(now), dayRow = staff ? null : await store.getLedger(dayRowId(user.id, day));
    const today = Math.max(0, Number(dayRow?.amount ?? 0));
    let chunk = left;
    if (!staff) {
      if (['FROZEN', 'CLOSED'].includes(user.accountStatus)) return 'WAITING';
      chunk = limitOverage(describeLimit({ ...user, dayVolume: today, dayVolumeDate: day }, now), left).fits;
      if (left > 0 && !(chunk > 0)) return 'WAITING';
    }
    const rest = round2(left - chunk);
    const nextLedger = { ...carry, amount: rest, status: rest > 0 ? 'RESERVED' : 'COUNTED' };
    const nextUser = { ...user, lifetimeVolume: round2(Math.max(0, user.lifetimeVolume ?? 0) + chunk) };
    const dayUse = staff || chunk === 0 ? undefined : { prior: dayRow, next: { id: dayRowId(user.id, day), userId: user.id, agreementId: `DAY#${day}`,
      amount: round2(today + chunk), status: 'COUNTED', createdAt: dayRow?.createdAt ?? iso() } };
    if (await store.commit([{ user, ledger: carry, nextUser, nextLedger, ...(dayUse ? { day: dayUse } : {}) }])) {
      await audit(client, staff ? 'STAFF_CASE' : 'SYSTEM:OVER_LIMIT', 'limit.overLimitCounted', a.id, { counted: chunk, stillOver: rest, day: staff ? null : day, staffReleased: staff });
      return rest > 0 ? 'WAITING' : 'CLEAR';
    }
    // Someone else changed the seller's use first: read again.
  }
  return 'WAITING';
}

/**
 * For the payout sweep, just before paying a deal. True when its payout must wait: the hold is placed (once), the
 * seller is told how much and why, and staff get a case.
 */
export async function overLimitPayoutWaits(client: any, a: any, store?: VolumeStore): Promise<boolean> {
  if (await settleOverLimit(client, a, store) !== 'WAITING') return false;
  const held = await updateAgreementIf(client, { id: a.id, payoutHold: true, payoutHoldReason: OVER_LIMIT_HOLD, lastUpdatedBy: 'SYSTEM:OVER_LIMIT' },
    { and: [{ status: { eq: a.status } }, { or: [{ payoutHold: { attributeExists: false } }, { payoutHold: { ne: true } }] }] });
  if (!held) return true;
  const carry = await (store ?? client.volumeStore ?? dynamoVolumeStore).getLedger(overLimitRowId(a.id, a.recipientId));
  const over = round2(Number(carry?.amount ?? 0)), item = itemAmountOf(a);
  await audit(client, 'SYSTEM:OVER_LIMIT', 'payout.holdOverLimit', a.id, { stillOver: over, itemAmount: item });
  try {
    await client.models.ExceptionCase.create({ id: overLimitCaseId(a.id), kind: 'LIMIT_BREACH', severity: 'MEDIUM', status: 'OPEN', agreementId: a.id, userId: a.recipientId,
      summary: `Payout held: ${naira(over)} of this ${naira(item)} deal was over the seller's limit when they accepted it`,
      suggestedAction: 'Nothing to do: the payout is sent by itself once the part over fits within the seller\'s daily limit (usually the next day). Marking this case Resolved releases it now without waiting for the limit, so only do that after checking the seller.',
      createdAt: iso() });
  } catch (error) { console.error('OVER_LIMIT_CASE_FAILED', { agreementId: a.id, error }); }
  await createActivityRecord(client, a.recipientId, 'PAYMENT', 'Your payout is waiting on your limit',
    `${naira(over)} of this ${naira(item)} deal was over your account limit when you accepted it. Your whole payout for this deal is held until that part fits within your daily limit, usually the next day. Raising your limit can release it sooner. Your money is safe.`,
    a.id, undefined, undefined, `over-limit-held-${a.id}`).catch(() => undefined);
  return true;
}

/** For the payout sweep, on a deal held for its limit: lifts the hold once everything is counted (the next sweep pays). */
export async function liftOverLimitHold(client: any, a: any, store?: VolumeStore): Promise<boolean> {
  if (!a.payoutHold || a.payoutHoldReason !== OVER_LIMIT_HOLD) return false;
  if (await settleOverLimit(client, a, store) === 'WAITING') return false;
  const lifted = await updateAgreementIf(client, { id: a.id, payoutHold: false, payoutHoldReason: null, lastUpdatedBy: 'SYSTEM:OVER_LIMIT' },
    { and: [{ payoutHold: { eq: true } }, { payoutHoldReason: { eq: OVER_LIMIT_HOLD } }] });
  if (!lifted) return false;
  await audit(client, 'SYSTEM:OVER_LIMIT', 'payout.releaseOverLimit', a.id, {});
  const { data: c } = await client.models.ExceptionCase.get({ id: overLimitCaseId(a.id) });
  if (c && c.status !== 'RESOLVED') await client.models.ExceptionCase.update({ id: c.id, status: 'RESOLVED' }).catch(() => undefined);
  await createActivityRecord(client, a.recipientId, 'PAYMENT', 'Your held payout is on its way',
    'The part of this deal that was over your limit now fits within it, so your payout will be sent shortly.',
    a.id, undefined, undefined, `over-limit-released-${a.id}`).catch(() => undefined);
  return true;
}
