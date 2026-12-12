import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { attemptDecision, isLocked, lockIdentity, openAttemptReview } from '../functions/shared/identity-attempts';

const now = Date.parse('2026-11-25T12:00:00Z');
const ago = (h: number) => new Date(now - h * 3_600_000).toISOString();
const fail = (h: number, reason = 'FACE_MISMATCH') => ({ createdAt: ago(h), status: 'FAILED', failureReason: reason });

test('three attempts in 24 hours go to manual review instead of a flat block', () => {
  assert.deepEqual(attemptDecision([], null, now), { action: 'ALLOW', attemptsLeft: 3 });
  assert.deepEqual(attemptDecision([fail(1), fail(2)], null, now), { action: 'ALLOW', attemptsLeft: 1 });
  assert.deepEqual(attemptDecision([fail(1), fail(2), fail(3)], null, now), { action: 'REVIEW' });
  // Attempts older than 24 hours no longer use up the day.
  assert.deepEqual(attemptDecision([fail(25), fail(26), fail(27)], null, now), { action: 'ALLOW', attemptsLeft: 3 });
});

test('five failures in seven days lock verification; a provider outage never counts', () => {
  const five = [fail(30), fail(50), fail(70), fail(100), fail(1)];
  assert.deepEqual(attemptDecision(five, null, now), { action: 'LOCK' });
  assert.deepEqual(attemptDecision([...five.slice(0, 4), fail(1, 'PROVIDER_ERROR')], null, now).action, 'ALLOW');
  assert.deepEqual(attemptDecision([fail(30), fail(50), fail(70), fail(100), fail(8 * 24)], null, now).action, 'ALLOW');
});

test('a lock stays until an admin unlocks it, and the unlock is a fresh start', () => {
  const five = [fail(30), fail(50), fail(70), fail(100), fail(1)];
  assert.equal(attemptDecision(five, { lockedAt: ago(1) }, now).action, 'LOCKED');
  const unlocked = { lockedAt: ago(1), unlockedAt: ago(0.5) };
  assert.equal(isLocked(unlocked), false);
  assert.deepEqual(attemptDecision(five, unlocked, now), { action: 'ALLOW', attemptsLeft: 3 });
  // Locked again after the unlock: locked.
  assert.equal(isLocked({ lockedAt: ago(0.1), unlockedAt: ago(0.5) }), true);
});

test('locking writes the lock and one risk case; daily review opens one case per day', async () => {
  const db = new FakeDb(); const client: any = db.client();
  await lockIdentity(client, 'u', new Date(now));
  assert.equal(db.rows('IdentityLock')[0].lockedAt, new Date(now).toISOString());
  assert.equal(db.rows('ExceptionCase').filter((c: any) => c.id.startsWith('identity-lock-u-')).length, 1);
  await openAttemptReview(client, 'u', new Date(now));
  await openAttemptReview(client, 'u', new Date(now + 3_600_000));
  assert.equal(db.rows('ExceptionCase').filter((c: any) => c.id.startsWith('identity-review-u-')).length, 1);
});

test('a BVN reply with no NIN to link does not use an attempt or count towards the lock', () => {
  const five = [fail(30), fail(50), fail(70), fail(100)];
  assert.equal(attemptDecision([...five, fail(1, 'IDENTITY_LINK_REQUIRED')], null, now).action, 'ALLOW');
  assert.deepEqual(attemptDecision([fail(1, 'IDENTITY_LINK_REQUIRED'), fail(2, 'IDENTITY_LINK_REQUIRED'), fail(3, 'IDENTITY_LINK_REQUIRED')], null, now), { action: 'ALLOW', attemptsLeft: 3 });
});

test('a photo with no face or several faces is a retake: it uses no attempt, up to 10 a day', () => {
  const retakes = (n: number) => Array.from({ length: n }, (_, i) => fail(i + 1, i % 2 ? 'MULTIPLE_FACES' : 'FACE_NOT_DETECTED'));
  assert.deepEqual(attemptDecision(retakes(9), null, now), { action: 'ALLOW', attemptsLeft: 3 });
  assert.equal(attemptDecision(retakes(10), null, now).action, 'REVIEW');
  assert.equal(attemptDecision([...retakes(4), fail(30), fail(31), fail(32), fail(33)], null, now).action, 'ALLOW', 'retakes never count towards the 7-day lock');
});
