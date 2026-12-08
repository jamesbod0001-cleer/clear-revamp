import test from 'node:test';
import assert from 'node:assert/strict';
import { bankReasonText, moneyComing, payoutFailure, sellerMayRetry, MAX_PAYOUT_ATTEMPTS } from './seller-cash';

const now = Date.parse('2026-12-08T15:00:00Z');
const fail = (min: number, reason = 'Account restricted by bank') => ({ status: 'FAILED', amount: 449_950, fee: 50, failureReason: reason, createdAt: new Date(now - min * 60_000).toISOString() });

test('the bank’s refusal is said plainly, and unknown codes say only that it refused', () => {
  assert.equal(bankReasonText('PND on account'), 'Account restricted');
  assert.equal(bankReasonText('Invalid account number'), 'Account number not found');
  assert.equal(bankReasonText('xyz-123'), 'The bank refused the transfer');
});

test('a first failure says when Cleer tries again; used-up tries wait for the seller', () => {
  const one = payoutFailure([fail(5)], {}, now);
  assert.equal(one.failed, true);
  assert.equal(one.amount, 450_000);
  assert.equal(one.reason, 'Account restricted');
  assert.equal(one.attemptsLeft, MAX_PAYOUT_ATTEMPTS - 1);
  assert.equal(one.nextTryAt, new Date(now + 10 * 60_000).toISOString(), '15 minutes after the failure');
  const two = payoutFailure([fail(90), fail(30)], {}, now);
  assert.equal(two.nextTryAt, new Date(now + 30 * 60_000).toISOString(), 'an hour after the second');
  const three = payoutFailure([fail(200), fail(100), fail(10)], { payoutHold: true }, now);
  assert.equal(three.waitingForYou, true);
  assert.equal(three.nextTryAt, null);
  assert.equal(payoutFailure([fail(10), { status: 'SUCCESSFUL', amount: 1 }], {}, now).failed, false);
  assert.equal(payoutFailure([fail(10)], { payoutAttemptsBase: 1 }, now).failed, false, 'failures before a retry was granted don’t count');
});

test('a seller may ask to try the same account again only after the tries ran out, and not too often', () => {
  const used = payoutFailure([fail(200), fail(100), fail(10)], { payoutHold: true }, now);
  assert.deepEqual(sellerMayRetry(used, { payoutHold: true, payoutHoldReason: 'PAYOUT_FAILED' }, now), { ok: true });
  assert.equal(sellerMayRetry(used, { payoutHold: true, payoutHoldReason: 'NAME_MISMATCH' }, now).why, 'OTHER_HOLD');
  assert.equal(sellerMayRetry(used, { payoutHold: true, payoutHoldReason: 'PAYOUT_FAILED', sellerPayoutRetryAt: new Date(now - 3600_000).toISOString() }, now).why, 'TOO_SOON');
  assert.equal(sellerMayRetry(payoutFailure([fail(5)], {}, now), {}, now).why, 'STILL_TRYING');
});

test('money coming is listed by day with the next week’s total', () => {
  const r = moneyComing([
    { id: 'a', shortCode: 'A1', description: 'Sofa set', amount: 180_000, status: 'READY_FOR_RELEASE', releaseEligibleAt: '2026-12-08T18:00:00Z' },
    { id: 'b', description: 'Logo design', amount: 60_000, status: 'IN_PROGRESS', disbursementType: 'MILESTONES', activeMilestoneAmount: 20_000, activeMilestoneName: 'Stage 2', activeMilestoneExpectedReleaseDate: '2026-12-12' },
    { id: 'c', description: 'Catering', amount: 170_000, status: 'FUNDED', expectedReleaseDate: '2026-12-30' },
    { id: 'd', description: 'Disputed', amount: 99_000, status: 'DISPUTED', expectedReleaseDate: '2026-12-09' },
    { id: 'e', description: 'Unpaid', amount: 5_000, status: 'AWAITING_FUNDING' },
  ], now);
  assert.deepEqual(r.items.map(i => i.id), ['a', 'b', 'c']);
  assert.equal(r.items[1].kind, 'STAGE');
  assert.equal(r.items[1].amount, 20_000);
  assert.equal(r.nextDaysTotal, 200_000);
  assert.equal(r.nextDaysDeals, 2);
});
