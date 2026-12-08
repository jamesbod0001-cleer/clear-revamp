import { createHmac } from 'node:crypto';
import { RULES } from './rules';
import { toKobo, fromKobo } from './money';

/** Account limits are LIFETIME volume per tier (sum of agreements that reached FUNDED, either side). */
export const TIER_LIMITS = RULES.limits;
export type Tier = keyof typeof TIER_LIMITS;
const NEXT: Record<Tier, Tier | null> = { PHONE: 'NIN', NIN: 'BUSINESS', BUSINESS: null };

export const tierOf = (u: { kycTier?: string | null }): Tier =>
  (u.kycTier === 'NIN' || u.kycTier === 'BUSINESS') ? u.kycTier : 'PHONE';

export function describeLimit(user: { kycTier?: string | null; lifetimeVolume?: number | null; reservedVolume?: number | null }) {
  const tier = tierOf(user);
  const limit = TIER_LIMITS[tier];
  const used = fromKobo(toKobo(Math.max(0, user.lifetimeVolume ?? 0)) + toKobo(Math.max(0, user.reservedVolume ?? 0)));
  const next = NEXT[tier];
  return { tier, limit, used, remaining: Math.max(0, limit - used), nextTier: next, nextLimit: next ? TIER_LIMITS[next] : null };
}

/** What the account holder can do next, by tier. The top tier has no further check to pass. */
const NEXT_STEP: Record<Tier, string> = {
  PHONE: 'Verify your NIN to continue.',
  NIN: 'Verify your business to continue.',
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

export class LimitExceededError extends Error {
  constructor(public userId: string, public tier: Tier, public remaining: number) {
    super(`LIMIT_EXCEEDED|Your account can transact ₦${TIER_LIMITS[tier].toLocaleString('en-NG')} in total and has ₦${remaining.toLocaleString('en-NG')} left. ${NEXT_STEP[tier]}`);
    this.name = 'LIMIT_EXCEEDED';
  }
}

export async function assertWithinLimit(client: any, userId: string, amount: number) {
  const { data: user } = await client.models.User.get({ id: userId });
  if (!user) throw new Error('USER_NOT_FOUND');
  if (user.accountStatus === 'FROZEN' || user.accountStatus === 'CLOSED') {
    const e = new Error('ACCOUNT_RESTRICTED|Your account is restricted. Contact support.'); e.name = 'ACCOUNT_RESTRICTED'; throw e;
  }
  const d = describeLimit(user);
  if (!Number.isFinite(amount) || amount <= 0) throw new Error('INVALID_AMOUNT');
  if (d.tier === 'PHONE' ? toKobo(amount) >= toKobo(d.remaining) : toKobo(amount) > toKobo(d.remaining)) throw new LimitExceededError(userId, d.tier, d.remaining);
  return d;
}

/** Both parties must have headroom before money moves. */
export async function assertAgreementWithinLimits(client: any, agreement: { amount: number; senderId?: string | null; recipientId?: string | null }) {
  for (const id of [agreement.senderId, agreement.recipientId]) if (id) await assertWithinLimit(client, id, agreement.amount);
}

export const hmac = (value: string, pepper: string) => createHmac('sha256', pepper).update(value).digest('hex');
