import { ratingSummary, ratingTrustPoints } from './rating-summary';
import { createActivityRecord } from './activity.utils';
import { RULES } from './rules';

/** Trust 0..100. Shown in the app, gates storefronts (≥ 60). Star ratings from others move it (see rating-summary.ts). */
export function computeTrust(u: any) {
  const completed = u.completedCount ?? 0;
  let t = 40 + Math.min(40, completed * 4);
  if (u.kycTier === 'NIN' || u.kycTier === 'BUSINESS') t += 10;
  if (u.kycTier === 'BUSINESS') t += 5;
  if (u.isEmailVerified) t += 5;
  t -= 20 * (u.lostDisputes ?? 0);
  t += ratingTrustPoints(u);
  t += u.trustAdjust ?? 0;
  return Math.max(0, Math.min(100, t));
}
/** Cleer Level, as the prototype's levels table: Bronze needs 1+ completed transaction, so a new account has no level (null) yet. */
export function computeLevel(u: any): 'BRONZE' | 'SILVER' | 'GOLD' | 'PLATINUM' | null {
  const c = u.completedCount ?? 0, lost = u.lostDisputes ?? 0, tier = u.kycTier ?? 'PHONE';
  if (c < 1) return null;
  if (c >= 200 && tier === 'BUSINESS') return 'PLATINUM';
  if (c >= 50 && tier !== 'PHONE') return 'GOLD';
  if (c >= 25 && lost === 0) return 'SILVER';
  return 'BRONZE';
}

/** Points taken off the Trust Score when someone cancels an agreement the other side has already accepted, before it is funded. */
export const CANCEL_AFTER_ACCEPT_PENALTY = 5;
export const CANCEL_AFTER_ACCEPT_HEADING = 'Cancelled an agreement after the other party accepted it';

/** Recompute + persist trust/level for one user (call after any input changes). */
export async function refreshTrust(client: any, userId: string, patch: Record<string, any> = {}, requireSave = false) {
  const { data: u, errors } = await client.models.User.get({ id: userId });
  if (errors?.length) throw new Error('User trust profile could not be read');
  if (!u) {
    if (requireSave) throw new Error('User trust profile is unavailable');
    return;
  }
  // Ratings are refreshed with the score; a lookup failure keeps the last known rating rather than blocking the update.
  const rating = await ratingSummary(client, userId).then(r => ({ ratingAvg: r.avg, ratingCount: r.count })).catch(() => ({}));
  const next = { ...u, ...rating, ...patch };
  const saved = await client.models.User.update({ id: userId, ...rating, ...patch, trustScore: computeTrust(next), level: computeLevel(next) });
  if (requireSave && (saved.errors?.length || !saved.data?.id)) throw new Error('User trust profile could not be saved');
}

/**
 * Stores the new score and writes one TrustEvent for the change. The event carries the points the score
 * actually moved (after clamping), so the history always adds up to the current score.
 * With an entityId the same heading for the same entity is written only once (retries cannot double-count).
 */
export async function applyTrustChange(client: any, userId: string, change: { points?: number; heading: string; entityId?: string }) {
  const { data: u, errors } = await client.models.User.get({ id: userId });
  if (errors?.length || !u) throw new Error('User trust profile could not be read');
  if (change.entityId) {
    const { data: seen } = await client.models.TrustEvent.list({ filter: { userId: { eq: userId }, entityId: { eq: change.entityId }, heading: { eq: change.heading } } });
    if (seen?.length) return;
  }
  const before = computeTrust(u);
  const adjust = (u.trustAdjust ?? 0) + (change.points ?? 0);
  const next = { ...u, trustAdjust: adjust };
  const after = computeTrust(next);
  const saved = await client.models.User.update({ id: userId, trustAdjust: adjust, trustScore: after, level: computeLevel(next) });
  if (saved.errors?.length || !saved.data?.id) throw new Error('User trust profile could not be saved');
  await client.models.TrustEvent.create({
    userId, heading: change.heading, points: after - before, scoreAfter: after, entityId: change.entityId ?? null, createdAt: new Date().toISOString(),
  });
  await trustDropAlert(client, userId, before, after, change.heading);
}

/** The band a score sits in (0 highest), as the app shows it. */
export function trustBandRank(score: number) {
  const b = RULES.trust.bands;
  return score >= b.excellent ? 0 : score >= b.good ? 1 : score >= b.building ? 2 : 3;
}
/** Whether a score change is worth an alert: a fall of RULES.trust.alertDrop points or more, or into a lower band. */
export const trustDropWorthAlert = (before: number, after: number) => after < before && (before - after >= RULES.trust.alertDrop || trustBandRank(after) > trustBandRank(before));

/**
 * "Your trust score went down": tells the user why and opens their score history, where they can ask for a review.
 * Best effort: a failed alert never undoes the score change.
 */
export async function trustDropAlert(client: any, userId: string, before: number, after: number, why: string) {
  if (!trustDropWorthAlert(before, after)) return;
  await createActivityRecord(client, userId, 'AGREEMENT', TRUST_DROP_HEADING, `${why}. Your score is now ${after}. See why, and ask for a review if it looks wrong.`, TRUST_ALERT_ENTITY).catch(() => undefined);
}
export const TRUST_DROP_HEADING = 'Your trust score went down';
/** The entity a trust alert carries, so a tapped push opens the score history (agreement-activity.ts). */
export const TRUST_ALERT_ENTITY = 'trust:score';

/** Records a score change computed elsewhere (formula-driven changes such as a completed deal). */
export async function recordTrustMove(client: any, userId: string, before: number, after: number, heading: string, entityId?: string) {
  if (before === after) return;
  await client.models.TrustEvent.create({ userId, heading, points: after - before, scoreAfter: after, entityId: entityId ?? null, createdAt: new Date().toISOString() });
  await trustDropAlert(client, userId, before, after, heading);
}

/** A dispute was decided against this user: lostDisputes goes up by one and the score drop is recorded. */
export async function recordLostDispute(client: any, userId: string, disputeId: string) {
  const { data: u, errors } = await client.models.User.get({ id: userId });
  if (errors?.length || !u) throw new Error('User trust profile could not be read');
  const before = computeTrust(u);
  const next = { ...u, lostDisputes: (u.lostDisputes ?? 0) + 1 };
  const after = computeTrust(next);
  const saved = await client.models.User.update({ id: userId, lostDisputes: next.lostDisputes, trustScore: after, level: computeLevel(next) });
  if (saved.errors?.length || !saved.data?.id) throw new Error('User trust profile could not be saved');
  await recordTrustMove(client, userId, before, after, 'A dispute was decided against you', disputeId);
}
