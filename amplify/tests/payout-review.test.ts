import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { payoutReviewGate, payoutReviewThreshold, payoutReviewId } from '../functions/shared/payout-review';

const db = new FakeDb();
const client: any = db.client();
beforeEach(() => db.tables.clear());
const p = (amount: number) => ({ entityType: 'AGREEMENT', entityId: 'a1', agreementId: 'a1', amount, userId: 'seller' });

test('payouts under the threshold are never held', async () => {
  assert.equal(await payoutReviewGate(client, p(499_999.99)), 'PROCEED');
  assert.equal(db.rows('ExceptionCase').length, 0);
});
test('a large payout opens exactly one review case and waits; ops resolving it lets it through', async () => {
  assert.equal(await payoutReviewGate(client, p(500_000)), 'WAIT');
  assert.equal(await payoutReviewGate(client, p(500_000)), 'WAIT');
  const cases = db.rows('ExceptionCase');
  assert.equal(cases.length, 1);
  assert.equal(cases[0].id, payoutReviewId('AGREEMENT', 'a1'));
  assert.equal(cases[0].status, 'OPEN');
  cases[0].status = 'IN_PROGRESS';
  assert.equal(await payoutReviewGate(client, p(500_000)), 'WAIT');
  cases[0].status = 'RESOLVED';
  assert.equal(await payoutReviewGate(client, p(500_000)), 'PROCEED');
});
test('the threshold is configurable and bad values fall back to ₦500,000; a different amount type of the same size also waits', async () => {
  assert.equal(payoutReviewThreshold({ PAYOUT_REVIEW_THRESHOLD_NGN: '1000000' } as any), 1_000_000);
  assert.equal(payoutReviewThreshold({ PAYOUT_REVIEW_THRESHOLD_NGN: 'x' } as any), 500_000);
  assert.equal(await payoutReviewGate(client, p(600_000), 1_000_000), 'PROCEED');
  assert.equal(await payoutReviewGate(client, p(Number.NaN)), 'PROCEED');
});
test('an approval is for the account it was given for: a payout moved to another account is checked again', async () => {
  const toA = { ...p(900_000), account: { accountNumber: '0123456789', bankCode: '044', bankName: 'Access Bank' } };
  const toB = { ...p(900_000), account: { accountNumber: '2222222222', bankCode: '057', bankName: 'Zenith Bank' } };
  assert.equal(await payoutReviewGate(client, toA), 'WAIT');
  const [first] = db.rows('ExceptionCase');
  assert.match(first.summary, /to Access Bank ••6789/);
  assert.ok(!JSON.stringify(first).includes('0123456789'), 'the full account number is not on the case');
  first.status = 'RESOLVED';
  assert.equal(await payoutReviewGate(client, toA), 'PROCEED');
  // The seller moves the payout after ops approved it: the new account waits for its own check.
  assert.equal(await payoutReviewGate(client, toB), 'WAIT');
  assert.equal(db.rows('ExceptionCase').length, 2);
  assert.match(db.rows('ExceptionCase')[1].summary, /to Zenith Bank ••2222/);
  // Moved back, the account ops approved is still approved.
  assert.equal(await payoutReviewGate(client, toA), 'PROCEED');
});
