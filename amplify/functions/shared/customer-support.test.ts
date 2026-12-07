import test from 'node:test';
import assert from 'node:assert/strict';
import { describeAccess, describeDeliveries, describeIdentity } from './customer-support';

const attrs = (o: Record<string, string>) => Object.entries(o).map(([Name, Value]) => ({ Name, Value }));
const now = Date.parse('2026-11-30T12:00:00Z');
const at = (h: number) => new Date(now - h * 3_600_000).toISOString();

test('access explains why sign-in fails and only offers a reset when a code can reach the customer', () => {
  const ok = describeAccess({ UserStatus: 'CONFIRMED', Enabled: true, UserAttributes: attrs({ phone_number_verified: 'true' }) }, { accountStatus: 'ACTIVE' });
  assert.equal(ok.canSendReset, true);
  assert.deepEqual(ok.problems, []);
  const noContact = describeAccess({ UserStatus: 'CONFIRMED', Enabled: true, UserAttributes: attrs({ phone_number_verified: 'false' }) }, null);
  assert.equal(noContact.canSendReset, false);
  assert.ok(noContact.problems.some(p => p.code === 'NO_VERIFIED_CONTACT'));
  const frozen = describeAccess({ UserStatus: 'CONFIRMED', Enabled: false, UserAttributes: attrs({ email_verified: 'true' }) }, { accountStatus: 'FROZEN' });
  assert.equal(frozen.canSendReset, false);
  assert.deepEqual(frozen.problems.map(p => p.code), ['RESTRICTED']);
  const mfa = describeAccess({ UserStatus: 'RESET_REQUIRED', Enabled: true, UserMFASettingList: ['SOFTWARE_TOKEN_MFA'], UserAttributes: attrs({ email_verified: 'true' }) }, {});
  assert.deepEqual(mfa.mfa, ['AUTHENTICATOR']);
  assert.deepEqual(mfa.problems.map(p => p.fix), ['access.resetPassword', 'access.clearMfa']);
  assert.deepEqual(describeAccess(null, null).problems.map(p => p.code), ['NO_LOGIN']);
});

test('identity shows the lock, attempts left and plain reasons; an unlock is a fresh start', () => {
  const rows = [
    ...[30, 40, 50, 60].map(h => ({ id: `l${h}`, status: 'FAILED', failureReason: 'LIVENESS_FAILED', createdAt: at(h) })),
    { id: 'r', status: 'FAILED', failureReason: 'REJECTED_BY_REVIEW', createdAt: at(20) },
  ];
  const locked = describeIdentity(rows, { lockedAt: at(19) }, 0, { kycTier: 'PHONE' }, now);
  assert.equal(locked.locked, true);
  assert.equal(locked.attemptsLeft, 0);
  assert.match(locked.summary, /Locked/);
  assert.equal(locked.attempts[0].reasonText, 'A reviewer rejected the check.');
  const unlocked = describeIdentity([...rows, { id: 'u', status: 'FAILED', failureReason: 'NIN_IN_USE', createdAt: at(1) }],
    { lockedAt: at(19), unlockedAt: at(2) }, 0, { kycTier: 'PHONE' }, now);
  assert.equal(unlocked.locked, false);
  assert.equal(unlocked.attemptsLeft, 2);
  assert.match(unlocked.attempts[0].reasonText!, /already verified on another Cleer account/);
  const review = describeIdentity([{ id: 'm', status: 'MANUAL_REVIEW', failureReason: 'NAME_MISMATCH', createdAt: at(1) }], null, 0, {}, now);
  assert.equal(review.inReviewId, 'm');
  assert.match(review.summary, /waiting for a reviewer/);
  const verified = describeIdentity([{ id: 'v', status: 'VERIFIED', createdAt: at(1) }], null, 1, { kycTier: 'NIN', idType: 'NIN' }, now);
  assert.equal(verified.verified, true);
  assert.equal(verified.holdsIdClaim, true);
  assert.equal(describeIdentity([], null, 0, null, now).summary, 'Not started.');
});

test('deliveries flag problems and shipments that have gone quiet', () => {
  const shipments = [
    { id: 's1', agreementId: 'a1', status: 'ISSUE', createdAt: at(5) },
    { id: 's2', agreementId: 'a1', status: 'IN_TRANSIT', createdAt: at(100) },
    { id: 's3', agreementId: 'a2', status: 'CONFIRMED', createdAt: at(200) },
  ];
  const events = new Map([
    ['s1', [{ type: 'BOOKED', createdAt: at(5) }, { type: 'ISSUE', note: 'Rider could not reach seller', createdAt: at(4) }]],
    ['s2', [{ type: 'PICKED_UP', createdAt: at(80) }]],
    ['s3', [{ type: 'BUYER_CONFIRMED', createdAt: at(150) }]],
  ]);
  const agreements = new Map([['a1', { id: 'a1', shortCode: 'CL-1', senderId: 'me' }], ['a2', { id: 'a2', shortCode: 'CL-2', senderId: 'other' }]]);
  const [issue, quiet, done] = describeDeliveries(shipments, events, agreements, 'me');
  assert.equal(issue.needsAttention, true);
  assert.equal(issue.issue?.note, 'Rider could not reach seller');
  assert.equal(issue.role, 'BUYER');
  assert.equal(quiet.stale, true);
  assert.equal(done.needsAttention, false);
  assert.equal(done.role, 'SELLER');
  assert.equal(done.statusText, 'Delivered and confirmed');
});
