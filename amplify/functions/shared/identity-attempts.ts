/**
 * Approved 25 Nov 2026: 3 attempts in 24 hours, then manual review. 5 failures in 7 days locks verification
 * and flags the account for the risk team; an admin can unlock. Provider outages never count against the user.
 */
export const ATTEMPTS_PER_DAY = 3;
export const FAILURES_PER_WEEK = 5;
const DAY = 86_400_000, WEEK = 7 * DAY;

type Row = { createdAt?: string | null; status?: string | null; failureReason?: string | null };
export type IdentityLockRow = { lockedAt?: string | null; unlockedAt?: string | null } | null | undefined;
export type AttemptDecision =
  | { action: 'ALLOW'; attemptsLeft: number }
  | { action: 'REVIEW' } | { action: 'LOCK' } | { action: 'LOCKED' };

export const isLocked = (lock: IdentityLockRow) =>
  !!lock?.lockedAt && (!lock.unlockedAt || Date.parse(lock.unlockedAt) < Date.parse(lock.lockedAt));

/** Photos the liveness check could not use: no face, or more than one. A retake, not a failed identity. */
export const CAPTURE_RETAKES = new Set(['FACE_NOT_DETECTED', 'MULTIPLE_FACES']);
/** Retakes allowed in 24 hours before the attempts go to review. Each one is still a paid liveness check. */
export const RETAKES_PER_DAY = 10;
/**
 * A provider outage, a BVN reply that carried no NIN (the old rule, before 11 Dec 2026) or a photo with no single face
 * is not the user's failure.
 */
export const countsAgainstUser = (r: Row) => r.failureReason !== 'PROVIDER_ERROR' && r.failureReason !== 'IDENTITY_LINK_REQUIRED'
  && !CAPTURE_RETAKES.has(String(r.failureReason));

export function attemptDecision(rows: Row[], lock: IdentityLockRow, now = Date.now()): AttemptDecision {
  if (isLocked(lock)) return { action: 'LOCKED' };
  // An admin unlock is a fresh start: earlier attempts no longer count.
  const after = lock?.unlockedAt ? Date.parse(lock.unlockedAt) : -Infinity;
  const at = (r: Row) => (r.createdAt ? Date.parse(r.createdAt) : NaN);
  const live = rows.filter(r => Number.isFinite(at(r)) && at(r) > after && countsAgainstUser(r));
  const failuresWeek = live.filter(r => r.status === 'FAILED' && now - at(r) <= WEEK).length;
  if (failuresWeek >= FAILURES_PER_WEEK) return { action: 'LOCK' };
  const usedDay = live.filter(r => ['FAILED', 'VERIFIED'].includes(r.status ?? '') && now - at(r) <= DAY).length;
  if (usedDay >= ATTEMPTS_PER_DAY) return { action: 'REVIEW' };
  const retakes = rows.filter(r => Number.isFinite(at(r)) && at(r) > after && CAPTURE_RETAKES.has(String(r.failureReason)) && now - at(r) <= DAY).length;
  if (retakes >= RETAKES_PER_DAY) return { action: 'REVIEW' };
  return { action: 'ALLOW', attemptsLeft: ATTEMPTS_PER_DAY - usedDay };
}

/** Locks verification and opens one risk case per lock. */
export async function lockIdentity(client: any, userId: string, now = new Date()) {
  const lockedAt = now.toISOString();
  const existing = (await client.models.IdentityLock.get({ id: userId })).data;
  const write = existing
    ? await client.models.IdentityLock.update({ id: userId, lockedAt })
    : await client.models.IdentityLock.create({ id: userId, lockedAt });
  if (write.errors?.length) throw new Error('Identity lock could not be saved');
  const id = `identity-lock-${userId}-${now.getTime()}`;
  const r = await client.models.ExceptionCase.create({ id, kind: 'OTHER', severity: 'HIGH', status: 'OPEN', userId,
    summary: `Identity verification locked after ${FAILURES_PER_WEEK} failures in 7 days`,
    suggestedAction: 'Review the attempts for fraud signals. Unlock with identity.unlock only if the person is genuine.',
    createdAt: lockedAt });
  if (r.errors?.length && !(await client.models.ExceptionCase.get({ id })).data) throw new Error('Identity lock case could not be saved');
}

/** One manual-review case per user per day once the daily attempts are used up. */
export async function openAttemptReview(client: any, userId: string, now = new Date()) {
  const id = `identity-review-${userId}-${now.toISOString().slice(0, 10)}`;
  if ((await client.models.ExceptionCase.get({ id })).data) return;
  const r = await client.models.ExceptionCase.create({ id, kind: 'OTHER', severity: 'MEDIUM', status: 'OPEN', userId,
    summary: `${ATTEMPTS_PER_DAY} identity verification attempts in 24 hours`,
    suggestedAction: 'Check the attempts and contact the user; approve manually or ask them to retry.',
    createdAt: now.toISOString() });
  if (r.errors?.length && !(await client.models.ExceptionCase.get({ id })).data) throw new Error('Identity review case could not be saved');
}
