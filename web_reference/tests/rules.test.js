// Run: node --test web/tests   (Node 18+). Pure logic only; no DOM.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { inspectionWindowMs, reminderPoints, urgencyPhase, RULES, refundBreakdown, paidByBuyer } from '../src/rules.js';
import { deliveredCardModel } from '../src/features/inspection/model.js';

const H = 3_600_000;

test('windows', () => {
  assert.equal(inspectionWindowMs({ deliveryMethod: 'MEETUP', isPerishable: true }), 0);
  assert.equal(inspectionWindowMs({ deliveryMethod: 'COURIER', isPerishable: true, sellerLevel: 'GOLD' }), 2 * H);
  assert.equal(inspectionWindowMs({ deliveryMethod: 'BUS' }), 24 * H);
  assert.equal(inspectionWindowMs({ deliveryMethod: 'RIDER', sellerLevel: 'PLATINUM' }), 12 * H);
});

test('reminders', () => {
  assert.deepEqual(reminderPoints(24 * H).map(r => r.key), ['12h', '4h', '1h']);
  assert.deepEqual(reminderPoints(12 * H).map(r => r.key), ['4h', '1h']);
  assert.deepEqual(reminderPoints(2 * H).map(r => r.key), ['1h', '15m']);
});

test('phases', () => {
  assert.equal(urgencyPhase(13 * H, 24 * H), 'calm');
  assert.equal(urgencyPhase(12 * H, 24 * H), 'soon');
  assert.equal(urgencyPhase(4 * H, 24 * H), 'urgent');
  assert.equal(urgencyPhase(0, 24 * H), 'closed');
  assert.equal(urgencyPhase(5 * H, 24 * H, true), 'paused');
  assert.equal(urgencyPhase(20 * 60_000, 2 * H), 'urgent');
});

test('limits are account limits', () => {
  assert.deepEqual(RULES.limits, { PHONE: 50_000, ID: 50_000, BOTH: 200_000, BUSINESS: 20_000_000 });
});

test('card model', () => {
  const now = Date.UTC(2026, 9, 30, 10, 0);
  const m = deliveredCardModel({ now, releaseEligibleAt: now + 3 * H, windowMs: 24 * H, amount: 1_150_000, seller: 'Chioma', item: 'iPhone 15 Pro Max, 256GB', tz: 'Europe/London' });
  assert.equal(m.phase, 'urgent');
  assert.equal(m.clock, '3h 00m 00s');
  assert.match(m.deadline, /^Today, 2:00pm \(Lagos\)$/);
  assert.match(m.local, /1:00pm/);
  assert.deepEqual(m.reminders.map(r => r.sent), [true, true, false]);
  assert.match(m.foot, /₦1,150,000 is released to Chioma/);
  const p = deliveredCardModel({ now, releaseEligibleAt: now + H, windowMs: 24 * H, paused: true, amount: 1, seller: '', item: 'x' });
  assert.equal(p.clock, 'Paused');
  assert.equal(p.local, null);
});

test('v7 refund fee policy', () => {
  const { paid, fee } = paidByBuyer(100_000, 'SENDER');      // buyer paid ₦102,500
  assert.equal(paid, 102_500); assert.equal(fee, 2_500);
  assert.deepEqual(refundBreakdown({ paid, gatewayFee: fee, reason: 'MUTUAL' }).refund, 100_000);           // fee kept
  assert.equal(refundBreakdown({ paid, gatewayFee: fee, reason: 'BUYER_BEFORE_ACCEPT' }).feeKept, 2_500);
  const nd = refundBreakdown({ paid, gatewayFee: fee, reason: 'SELLER_NO_DELIVERY' });
  assert.equal(nd.refund, 102_500); assert.equal(nd.recoverFromSeller, 2_500);                              // full + recover
  assert.equal(refundBreakdown({ paid, gatewayFee: fee, reason: 'SELLER_DECLINED' }).recoverFromSeller, 0); // Cleer absorbs
  const seller = paidByBuyer(100_000, 'RECIPIENT');          // seller bears fee: buyer paid ₦100,000
  assert.equal(refundBreakdown({ paid: seller.paid, gatewayFee: seller.fee, reason: 'MUTUAL' }).refund, 97_500);
  assert.equal(refundBreakdown({ paid, gatewayFee: fee, reason: 'MUTUAL', feeWaived: true }).refund, 102_500); // promo
  assert.equal(refundBreakdown({ paid, gatewayFee: fee, reason: 'ADMIN', adminFeeToBuyer: true, adminRecover: true }).recoverFromSeller, 2_500);
  assert.equal(RULES.cancellation.reviewAbove, 50_000);
});
