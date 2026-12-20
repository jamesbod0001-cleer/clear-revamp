// Run: node --test web/tests
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createAgreement, cancelOptions, actions, advance, SCENARIOS, H } from '../src/features/cancel/model.js';

const mk = (amount = 40_000, extra = {}) => createAgreement({ amount, ...extra });
const throwsCode = (fn, code) => assert.throws(fn, e => e.code === code);

test('buyer-created: cannot pay before the seller accepts', () => {
  const a = mk();
  assert.equal(a.status, 'AWAITING_RECIPIENT');
  assert.equal(cancelOptions(a, 'buyer').canPay, false);
  throwsCode(() => actions.pay(a), 'NOT_PAYABLE');
  const b = actions.accept(a);
  assert.equal(cancelOptions(b, 'buyer').canPay, true);
  assert.equal(actions.pay(b).paid, 41_000);
});

test('cancel before payment: instant, no refund', () => {
  const c = actions.cancelNow(actions.accept(mk()), 'buyer');
  assert.equal(c.status, 'CANCELLED'); assert.equal(c.cancelReason, 'UNPAID'); assert.equal(c.refund, null);
});

test('after payment: request → 24h → dispute, never an automatic refund', () => {
  let s = actions.requestCancel(actions.pay(actions.accept(mk())), 'buyer', 'Changed my mind');
  assert.equal(cancelOptions(s, 'buyer').canCancelNow, false);
  s = advance(s, 24 * H);
  assert.equal(s.status, 'DISPUTED'); assert.equal(s.refund, null);
});

test('mutual under ₦50k: refund = paid − fee', () => {
  let s = actions.requestCancel(actions.pay(actions.accept(mk())), 'seller', 'Out of stock');
  s = actions.respond(s, 'buyer', true);
  assert.equal(s.cancelReason, 'SELLER_CANCEL'); assert.equal(s.refund.refund, 41_000); assert.equal(s.refund.feeKept, 0); assert.equal(s.recovery.amount, 1_000); // seller asked → buyer made whole
});

test('buyer asks to cancel, seller agrees → fee kept (buyer’s choice)', () => {
  let s = actions.requestCancel(actions.pay(actions.accept(mk())), 'buyer', 'I no longer need it');
  s = actions.respond(s, 'seller', true);
  assert.equal(s.cancelReason, 'MUTUAL'); assert.equal(s.refund.refund, 40_000); assert.equal(s.refund.feeKept, 1_000); assert.equal(s.recovery, null);
});

test('mutual over ₦50k goes to review first', () => {
  let s = actions.requestCancel(actions.pay(actions.accept(mk(100_000))), 'buyer', 'Found it elsewhere');
  s = actions.respond(s, 'seller', true);
  assert.equal(s.request.status, 'REVIEW'); assert.equal(s.refund, null);
  s = actions.adminApprove(s);
  assert.equal(s.refund.refund, 100_000);
});

test('buyer can’t request once shipped; seller still can', () => {
  const s = actions.ship(actions.pay(actions.accept(mk())));
  assert.equal(cancelOptions(s, 'buyer').mustDispute, true);
  throwsCode(() => actions.requestCancel(s, 'buyer', 'Too slow!!'), 'NOT_ALLOWED');
  assert.equal(cancelOptions(s, 'seller').canRequest, true);
});

test('non-delivery: full refund incl. fee, recovered from the seller’s next payout', () => {
  let s = SCENARIOS.find(x => x[0] === 'overdue')[2](mk());
  assert.equal(cancelOptions(s, 'buyer').canNoDelivery, true);
  s = actions.noDelivery(s);
  assert.equal(s.refund.refund, 41_000); assert.equal(s.recovery.amount, 1_000);
  s = actions.nextSellerPayout(s, 50_000);
  assert.equal(s.sellerPayout.net, 49_000); assert.equal(s.recovery.status, 'RECOVERED');
});

test('not early: non-delivery cancel blocked before deliverBy + 48h', () => {
  const s = advance(actions.pay(actions.accept(mk())), 5 * 24 * H);
  throwsCode(() => actions.noDelivery(s), 'NOT_ALLOWED');
});

test('deadlines: pay 48h and accept 72h expire with no money moved', () => {
  assert.equal(SCENARIOS.find(x => x[0] === 'pay-expired')[2](mk()).cancelReason, 'PAY_EXPIRED');
  assert.equal(SCENARIOS.find(x => x[0] === 'no-accept')[2](mk()).cancelReason, 'UNPAID');
});

test('dispute for buyer: full refund + recovery', () => {
  const s = actions.disputeForBuyer(actions.ship(actions.pay(actions.accept(mk()))));
  assert.equal(s.refund.refund, 41_000); assert.equal(s.recovery.amount, 1_000);
});

test('seller pays the fee: buyer-choice refund deducts it from what they paid', () => {
  let s = actions.requestCancel(actions.pay(actions.accept(mk(40_000, { feeBearer: 'RECIPIENT' }))), 'buyer', 'Changed my mind');
  s = actions.respond(s, 'seller', true);
  assert.equal(s.refund.refund, 39_000);
});
