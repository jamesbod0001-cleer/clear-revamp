import test from 'node:test';
import assert from 'node:assert/strict';
import { evaluateCharge } from './funding-check';
import { collectTotal, fundingTarget } from './level-perks';

// A payment only funds a deal when it covers the deal amount plus the buyer's share of the payment fee.
// Cleer never carries that fee, so a transfer that leaves it out is refunded, not accepted.

const deal = (extra: any = {}) => ({ id: 'abcd1234-0000-0000-0000-000000000000', amount: 100000, currency: 'NGN', status: 'AWAITING_FUNDING', feeBearer: 'SENDER', ...extra });
const charge = (amount: number) => ({ id: 'c1', status: 'succeeded', amount, currency: 'NGN', reference: 'abcd1234-ref', meta: { cleer_agreement_id: deal().id } });
const check = (a: any, amount: number) => evaluateCharge(charge(amount), a, 'abcd1234-ref', fundingTarget(a));

test('an unpaid deal needs the full buyer total, to the kobo', () => {
  const a = deal();
  assert.equal(collectTotal(a), 102000);
  assert.deepEqual(check(a, 100000), { ok: false, reason: 'UNDERPAID' });
  assert.deepEqual(check(a, 101999.99), { ok: false, reason: 'UNDERPAID' });
  assert.equal(check(a, 102000).ok, true);
  assert.equal(check(a, 103800).ok, true, 'a foreign card pays more, never less');
});

test('the buyer’s share follows who agreed to pay the fee', () => {
  assert.equal(check(deal({ feeBearer: 'RECIPIENT' }), 100000).ok, true);
  assert.equal(check(deal({ feeBearer: 'SPLIT' }), 100000).ok, false);
  assert.equal(check(deal({ feeBearer: 'SPLIT' }), 101000).ok, true);
});

test('a deal that is already funded keeps verifying against its amount', () => {
  const funded = deal({ status: 'FUNDED' });
  assert.equal(fundingTarget(funded), 100000);
  assert.equal(check(funded, 100000).ok, true);
  assert.equal(evaluateCharge(charge(100000), funded, 'abcd1234-ref').ok, true);
  assert.equal(evaluateCharge(charge(99999), funded, 'abcd1234-ref').ok, false);
});
