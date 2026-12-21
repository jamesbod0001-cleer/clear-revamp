import { createHmac } from 'node:crypto';
import { RULES } from './rules';
import { toKobo, fromKobo } from './money';

/**
 * Account limits are DAILY per tier, as CBN's tiered KYC sets them (RULES.limits): the item price a person pays or is
 * paid in one Lagos day. A day's use is counted when money is held for a deal and given back if that hold is released
 * the same day. lifetimeVolume is still kept, for the record and for number recovery, but no longer limits anyone.
 *
 * Where it is kept: one VolumeLedger row per person per day (dayRowId), changed only inside the same DynamoDB
 * transaction as the hold (volume-reservations.ts), so two payments at the same moment cannot both use the same
 * allowance. It is a ledger row and not a User field because the data model cannot take another field (TS2590).
 */
export const TIER_LIMITS = RULES.limits;
export type Tier = keyof typeof TIER_LIMITS;
const NEXT: Record<Tier, Tier | null> = { PHONE: 'NIN', NIN: 'BOTH', BOTH: 'BUSINESS', BUSINESS: null };

/** The date in Lagos (UTC+1, no daylight saving), which is the day a limit runs over. */
export const lagosDay = (now: number = Date.now()) => new Date(now + 3_600_000).toISOString().slice(0, 10);

/** NIN is one verified number (NIN or BVN); BOTH is that plus the other one (secondIdAt). Nothing sets secondIdAt yet:
 * the add-a-second-ID step is not built, and it will need somewhere to record this (the data model is full, TS2590). */
export const tierOf = (u: { kycTier?: string | null; secondIdAt?: string | null }): Tier =>
  u.kycTier === 'BUSINESS' ? 'BUSINESS' : u.kycTier === 'NIN' ? (u.secondIdAt ? 'BOTH' : 'NIN') : 'PHONE';

/**
 * Where ID is required from day one (production), a phone-only account can transact nothing until it is verified.
 * backend.ts writes the answer into every function; see idRequiredFromDayOne in business-env.ts.
 */
export const idRequired = (source: Record<string, string | undefined> = process.env) => source.ID_REQUIRED_FROM_DAY_ONE === 'true';
export const limitFor = (tier: Tier, source: Record<string, string | undefined> = process.env) =>
  tier === 'PHONE' && idRequired(source) ? 0 : TIER_LIMITS[tier];

/** The id of the VolumeLedger row that holds what one person has used of one Lagos day's allowance. */
export const dayRowId = (userId: string, day: string = lagosDay()) => `DAY#${userId}#${day}`;

/**
 * The account with today's use read in, for describeLimit. This read is for telling someone early; the hold itself
 * re-reads and checks inside its transaction, which is what actually enforces the limit when many people pay at once.
 */
export async function withDayUse<T extends { id?: string | null }>(client: any, user: T, now: number = Date.now()) {
  const day = lagosDay(now);
  const row = user.id ? (await client.models?.VolumeLedger?.get({ id: dayRowId(user.id, day) }))?.data : null;
  return { ...user, dayVolume: Math.max(0, Number(row?.amount ?? 0)), dayVolumeDate: day };
}

type LimitUser = { kycTier?: string | null; secondIdAt?: string | null; dayVolume?: number | null; dayVolumeDate?: string | null };
/** What the account has used of today's allowance: nothing once the Lagos date has moved on. */
export const dayUsed = (user: LimitUser, now: number = Date.now()) =>
  user.dayVolumeDate === lagosDay(now) ? Math.max(0, user.dayVolume ?? 0) : 0;

export function describeLimit(user: LimitUser, now: number = Date.now()) {
  const tier = tierOf(user);
  const limit = limitFor(tier);
  const used = fromKobo(toKobo(dayUsed(user, now)));
  const next = NEXT[tier];
  return { tier, limit, used, remaining: Math.max(0, limit - used), nextTier: next, nextLimit: next ? limitFor(next) : null };
}

/** What the account holder can do next, by tier. The top tier has no further check to pass. */
const NEXT_STEP: Record<Tier, string> = {
  PHONE: 'Verify your NIN to continue.',
  NIN: 'Add your BVN to raise it, or try again tomorrow.',
  BOTH: 'Try again tomorrow, or contact Cleer Support to raise it.',
  BUSINESS: 'Contact Cleer Support to continue.',
};

/**
 * Edge-Limit-Mid: how much of a deal fits what is left of the limit. `fits` is the most, in whole naira, one deal
 * could be and still be accepted now (PHONE must stay below what is left, as assertWithinLimit checks; the others may
 * reach it); `overBy` is the rest. Mirror: apps/cleer_user/lib/domain/policies/limit_overage.dart.
 */
export function limitOverage(d: { tier: Tier; remaining: number }, amount: number) {
  const total = toKobo(Math.max(0, amount));
  const left = toKobo(Math.max(0, d.remaining));
  const room = d.tier === 'PHONE' ? left - 1 : left;
  const fitsKobo = room <= 0 ? 0 : room - room % 100;
  const fits = Math.min(total, fitsKobo);
  return { amount: fromKobo(total), fits: fromKobo(fits), overBy: fromKobo(total - fits) };
}

/**
 * Edge-Limit-Mid "accept anyway": the VolumeLedger row that carries the part of one deal that was over the seller's
 * limit when they accepted it. While it is RESERVED, its amount is not yet counted against any day's allowance and
 * the deal's whole payout waits (shared/over-limit-hold.ts). It is a ledger row, not an Agreement field, so nobody
 * can write it from the app (VolumeLedger is server-only) and the data model needs no new field.
 */
export const overLimitRowId = (agreementId: string, userId: string) => `OVERLIMIT#${agreementId}#${userId}`;
/** payoutHoldReason while a deal's payout waits for its over-limit part to be counted. */
export const OVER_LIMIT_HOLD = 'OVER_LIMIT';

/** Said when ID is required before the first transaction. The app reads its own words for this from the code below. */
export const ID_REQUIRED_TEXT = 'Verify your NIN or BVN before your first transaction. It takes about 2 minutes.';

export class LimitExceededError extends Error {
  /** True when the account has no allowance until its ID is verified, rather than having used one up. */
  readonly idRequired: boolean;
  constructor(public userId: string, public tier: Tier, public remaining: number) {
    // An account with no allowance at all has not reached a limit: it has not been verified yet.
    super(limitFor(tier) === 0
      ? `LIMIT_EXCEEDED|${ID_REQUIRED_TEXT}`
      : `LIMIT_EXCEEDED|Your account can pay or be paid ₦${limitFor(tier).toLocaleString('en-NG')} a day and has ₦${remaining.toLocaleString('en-NG')} left today. ${NEXT_STEP[tier]}`);
    this.name = 'LIMIT_EXCEEDED';
    this.idRequired = limitFor(tier) === 0;
  }
}

export async function assertWithinLimit(client: any, userId: string, amount: number) {
  const { data: user } = await client.models.User.get({ id: userId });
  if (!user) throw new Error('USER_NOT_FOUND');
  if (user.accountStatus === 'FROZEN' || user.accountStatus === 'CLOSED') {
    const e = new Error('ACCOUNT_RESTRICTED|Your account is restricted. Contact support.'); e.name = 'ACCOUNT_RESTRICTED'; throw e;
  }
  const d = describeLimit(await withDayUse(client, user));
  if (!Number.isFinite(amount) || amount <= 0) throw new Error('INVALID_AMOUNT');
  if (d.tier === 'PHONE' ? toKobo(amount) >= toKobo(d.remaining) : toKobo(amount) > toKobo(d.remaining)) throw new LimitExceededError(userId, d.tier, d.remaining);
  return d;
}

/** Both parties must have headroom before money moves. */
export async function assertAgreementWithinLimits(client: any, agreement: { amount: number; senderId?: string | null; recipientId?: string | null }) {
  for (const id of [agreement.senderId, agreement.recipientId]) if (id) await assertWithinLimit(client, id, agreement.amount);
}

export const hmac = (value: string, pepper: string) => createHmac('sha256', pepper).update(value).digest('hex');
