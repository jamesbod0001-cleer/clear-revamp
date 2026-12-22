import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { marshall } from '@aws-sdk/util-dynamodb';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';

// A deal whose escrow holds the item (₦10,000) and a courier fee (₦2,500) paid by the buyer in one payment.
// Rule under test: every naira goes to the seller, the courier or back to the buyer. Cleer never covers a cost.

// The bank transfer charge (rules.ts payoutSendCost / refundSendCost) is switched off here so these tests keep pinning
// the rules they are about. The charge itself is tested in amplify/tests/send-cost.test.ts.
process.env.PAYOUT_SEND_COST_NGN = '0';
process.env.REFUND_SEND_COST_NGN = '0';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();

const { handler: payouts } = await import('../functions/process-payouts/handler');
const { handler: refunds } = await import('../functions/process-refund/handler');
const { refundBreakdown, itemAmountOf, deliveryFeeOf, deliverySpentOf } = await import('../functions/shared/rules');
const { feeShares } = await import('../functions/shared/level-perks');
const { collaboratorPayoutAmounts } = await import('../functions/shared/collaborator-payouts');

const ID = 'dlv01234-ffff', REF = 'dlv01234-ref';
const past = new Date(Date.now() - 60_000).toISOString();
const ITEM = 10000, DELIVERY = 2500, TOTAL = 12500, FEE = 462.5, PAID = 12962.5;
const charge = { id: 'chg_1', status: 'succeeded', amount: PAID, currency: 'NGN', reference: REF, meta: { cleer_agreement_id: ID } };

function seed(agreement: Record<string, unknown> = {}) {
  db.tables.clear();
  const a = db.seed('Agreement', {
    id: ID, amount: TOTAL, deliveryFee: DELIVERY, deliveryFeeState: 'SPENT', currency: 'NGN', status: 'PROCESSING_RELEASE', releaseEligibleAt: past,
    senderId: 'buyer', recipientId: 'seller', initiatorRole: 'SENDER', initiatorId: 'buyer', participants: ['buyer', 'seller'],
    recipientAccountNumber: '0123456789', recipientBankCode: '058', disbursementType: 'ONE_TIME', ...agreement,
  });
  db.seed('Transaction', { id: 't1', agreementId: ID, reference: REF, flutterwaveId: 'chg_1', status: 'SUCCESSFUL', amount: PAID, gatewayFee: FEE, owner: 'buyer' });
  db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Person', accountStatus: 'ACTIVE' });
  db.seed('User', { id: 'buyer', firstName: 'Buyer', lastName: 'Person', phoneNumber: '+234' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', accountName: 'Seller Person', userId: 'seller', currency: 'NGN' });
  return a;
}
const stream = (o: Record<string, unknown>, n: Record<string, unknown>) => { db.seed('Agreement', n); return ({ Records: [{ eventName: 'MODIFY', dynamodb: { SequenceNumber: '1', OldImage: marshall(o, { removeUndefinedValues: true }), NewImage: marshall(n, { removeUndefinedValues: true }) } }] }) as any; };
const sent = (flw: any) => flw.transfers.reduce((s: number, t: any) => s + t.payment_instruction.amount.value, 0);
const refunded = (flw: any) => flw.refunds.reduce((s: number, r: any) => s + r.amount, 0);

beforeEach(() => { db.tables.clear(); });

test('the item price is the escrow less the courier fee, and a bad fee is ignored', () => {
  assert.equal(itemAmountOf({ amount: TOTAL, deliveryFee: DELIVERY }), ITEM);
  assert.equal(itemAmountOf({ amount: 1000 }), 1000);
  for (const bad of [-5, 0, 1000, 5000, NaN]) assert.equal(deliveryFeeOf({ amount: 1000, deliveryFee: bad }), 0, String(bad));
  assert.equal(deliverySpentOf({ amount: TOTAL, deliveryFee: DELIVERY, deliveryFeeState: 'QUOTED' }), 0);
  assert.equal(deliverySpentOf({ amount: TOTAL, deliveryFee: DELIVERY, deliveryFeeState: 'BOOKED' }), DELIVERY);
});

test('release pays the seller the item only; the courier fee stays to pay the courier', async () => {
  seed();
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  await payouts({}); await payouts({});
  assert.equal(flw.transfers.length, 1);
  assert.equal(sent(flw), ITEM);
  assert.equal(flw.refunds.length, 0);
});

test('a seller who carries the fee carries it on item plus delivery', async () => {
  seed({ feeBearer: 'RECIPIENT' });
  const flw = installFlutterwave({ charges: { chg_1: { ...charge, amount: TOTAL } } });
  await payouts({});
  assert.equal(sent(flw), ITEM - FEE);
});

test('a courier fee that was never used goes back to the buyer when the seller is paid', async () => {
  seed({ deliveryFeeState: 'QUOTED' });
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  await payouts({}); await payouts({});
  assert.equal(refunded(flw), DELIVERY);
  assert.equal(flw.refunds.length, 1);
  assert.equal(sent(flw), ITEM);
  assert.equal(db.rows('Agreement')[0].deliveryFeeState, 'RETURNED');
});

test('a dispute split divides the item only', async () => {
  seed({ statusReason: 'SPLIT:60' });
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  await payouts({});
  assert.equal(sent(flw), 6000);
  assert.equal(refunded(flw), 4000); // the buyer's 40% of the item; the courier was used, so delivery is not returned
});

test('buyer cancels by agreement after the courier collected: the delivery fee is not refunded', async () => {
  const a = seed({ status: 'IN_PROGRESS' });
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  const cancelled = { ...a, status: 'CANCELLED', cancelReason: 'MUTUAL' };
  await refunds(stream(a, cancelled), {} as any, () => {});
  assert.equal(refunded(flw), PAID - FEE - DELIVERY);
  assert.equal(db.rows('FeeRecovery').length, 0);
});

test('seller at fault after the courier collected: the payment fee and the delivery fee stay out of the refund, and the seller owes nothing', async () => {
  const a = seed({ status: 'IN_PROGRESS' });
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  const cancelled = { ...a, status: 'CANCELLED', cancelReason: 'SELLER_NO_DELIVERY' };
  await refunds(stream(a, cancelled), {} as any, () => {});
  assert.equal(refunded(flw), PAID - FEE - DELIVERY);
  assert.equal(refunded(flw), 10000);
  assert.equal(db.rows('FeeRecovery').length, 0);
});

// CEO, 21 Dec 2026: a parcel refused for the seller's fault, with the case decided for the buyer, gives the buyer the
// delivery back too; Cleer pays what the rider was already paid, writes it down per seller, and flags a seller at 3.
const refusedForSellerFault = (reason = 'DAMAGED') => ({ status: 'CANCELLED', cancelReason: 'DISPUTE_BUYER', autoReleaseBlocked: true, autoReleaseBlockReason: `REFUSED:${reason}` });

test('refused for the seller’s fault and decided for the buyer: the delivery comes back too, and Cleer’s cost is written down', async () => {
  const a = seed({ status: 'DISPUTED' });
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  const cancelled = { ...a, ...refusedForSellerFault() };
  await refunds(stream(a, cancelled), {} as any, () => {});
  await refunds(stream(a, cancelled), {} as any, () => {});
  assert.equal(flw.refunds.length, 1);
  assert.equal(refunded(flw), PAID - FEE, 'the item and the delivery; only the dispute rule on the payment fee applies');
  assert.deepEqual(db.rows('FeeRecovery').map((r: any) => [r.id, r.sellerId, r.amount, r.status, r.reason]), [[`DOOR-${ID}`, 'seller', DELIVERY, 'WAIVED', 'DOOR_SELLER_FAULT:DAMAGED']]);
  assert.equal(db.rows('ExceptionCase').filter((c: any) => String(c.id).startsWith('SELLER-DOOR-FAULT-')).length, 0, 'one refusal is not a pattern');
  assert.match(db.rows('Activity').map((r: any) => r.supportingText ?? '').join(' '), /Cleer paid it/);
});

test('the buyer’s own refusal, or a dispute that was not a refusal, still keeps the delivery out of the refund', async () => {
  for (const extra of [{ cancelReason: 'BUYER_REFUSED', autoReleaseBlockReason: null }, { cancelReason: 'DISPUTE_BUYER', autoReleaseBlockReason: 'REFUSED:CHANGED_MIND' }, { cancelReason: 'DISPUTE_BUYER', autoReleaseBlockReason: 'DISPUTE_HOLD_REVIEW' }]) {
    const a = seed({ status: 'DISPUTED' });
    const flw = installFlutterwave({ charges: { chg_1: charge } });
    await refunds(stream(a, { ...a, status: 'CANCELLED', ...extra }), {} as any, () => {});
    assert.equal(refunded(flw), PAID - FEE - DELIVERY, JSON.stringify(extra));
    assert.equal(db.rows('FeeRecovery').length, 0, JSON.stringify(extra));
  }
});

test('a seller’s third parcel refused for their fault sends them to staff, once, with Cleer’s total', async () => {
  const { recordCleerCoveredDelivery, cleerCoversDelivery } = await import('../functions/shared/door-outcome');
  db.tables.clear();
  const deal = (id: string) => ({ id, ...refusedForSellerFault('WRONG_ITEM') });
  assert.equal(cleerCoversDelivery(deal('x')), true);
  assert.deepEqual(await recordCleerCoveredDelivery(db.client(), deal('d1'), 'seller', 1000), { recorded: true, count: 1, flagged: false });
  assert.deepEqual(await recordCleerCoveredDelivery(db.client(), deal('d1'), 'seller', 1000), { recorded: false, count: 0, flagged: false }, 'the same deal twice counts once');
  assert.deepEqual(await recordCleerCoveredDelivery(db.client(), deal('d2'), 'seller', 1500), { recorded: true, count: 2, flagged: false });
  assert.deepEqual(await recordCleerCoveredDelivery(db.client(), deal('d3'), 'seller', 2000), { recorded: true, count: 3, flagged: true });
  assert.deepEqual(await recordCleerCoveredDelivery(db.client(), deal('d4'), 'seller', 500), { recorded: true, count: 4, flagged: true });
  const flags = db.rows('ExceptionCase').filter((c: any) => c.id === 'SELLER-DOOR-FAULT-seller');
  assert.equal(flags.length, 1);
  assert.match(flags[0].summary, /4 parcels/);
  assert.match(flags[0].summary, /5,000/);
  assert.equal(await recordCleerCoveredDelivery(db.client(), deal('d5'), 'other-seller', 0).then(r => r.recorded), false, 'nothing spent, nothing written');
});

test('seller cancels a paid deal with a courier already booked: the refund is paid less only the courier money, the fee goes back, and no debt is recorded', async () => {
  const a = seed({ status: 'IN_PROGRESS', deliveryFeeState: 'BOOKED' });
  assert.equal(deliverySpentOf(a as any), DELIVERY, 'a booked courier counts as money already spent');
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  const cancelled = { ...a, status: 'CANCELLED', cancelReason: 'SELLER_CANCEL' };
  await refunds(stream(a, cancelled), {} as any, () => {});
  await refunds(stream(a, cancelled), {} as any, () => {});
  assert.equal(flw.refunds.length, 1);
  assert.equal(refunded(flw), PAID - DELIVERY, 'everything paid less the 2,500 already spent on the courier; the payment fee goes back');
  assert.equal(db.rows('FeeRecovery').length, 0);
  const row = db.rows('Refund')[0];
  assert.deepEqual([row.amount, row.feeKept, row.feeRefunded, row.cancelReason], [PAID - DELIVERY, 0, true, 'SELLER_CANCEL']);
});

test('a seller with an open row from an earlier deal is paid in full, and the row stays open', async () => {
  seed();
  db.seed('FeeRecovery', { id: 'FEE-older-deal', sellerId: 'seller', sellerIds: ['seller'], agreementId: 'older-deal', amount: 400, reason: 'SELLER_CANCEL', status: 'OPEN' });
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  await payouts({});
  await payouts({});
  assert.equal(flw.transfers.length, 1);
  assert.equal(sent(flw), ITEM, 'the item in full: the buyer carries the fee here and the bank charge is off in this file');
  assert.deepEqual(db.rows('FeeRecovery').map((r: any) => [r.id, r.status, r.amount, r.recoveredOnPayoutId]), [['FEE-older-deal', 'OPEN', 400, undefined]]);
});

test('every reason a paid deal can be cancelled for gives the same refund from the same inputs, and the seller never owes; only a seller’s own cancellation hands the fee back', async () => {
  const { FEE_POLICY } = await import('../functions/shared/rules');
  // UNPAID and PAY_EXPIRED describe a deal that was never paid, so they are left out as reasons for a paid deal.
  const paidReasons = (Object.keys(FEE_POLICY) as (keyof typeof FEE_POLICY)[]).filter(r => r !== 'UNPAID' && r !== 'PAY_EXPIRED');
  assert.deepEqual([...paidReasons].sort(), ['ADMIN', 'BOOKING_EXPIRED', 'BUYER_BEFORE_ACCEPT', 'BUYER_REFUSED', 'CUSTOMER_NO_SHOW', 'DISPUTE_BUYER', 'MUTUAL', 'NOT_ACCEPTED', 'PARCEL_LOST', 'PROHIBITED', 'RETAINER_EXPIRED', 'SELLER_CANCEL', 'SELLER_DECLINED', 'SELLER_NO_DELIVERY', 'STOCK_UNAVAILABLE', 'TRIP_NOT_MADE']);
  const cases = [
    { in: { paid: PAID, gatewayFee: FEE }, refund: 12500 },
    { in: { paid: PAID, gatewayFee: FEE, deliverySpent: DELIVERY }, refund: 10000 },
    { in: { paid: PAID, gatewayFee: FEE, deliverySpent: DELIVERY, buyerCharges: 300 }, refund: 9700 },
    { in: { paid: PAID, gatewayFee: FEE, deliverySpent: DELIVERY, creditedBack: 250 }, refund: 9750 },
    { in: { paid: PAID, gatewayFee: FEE, deliverySpent: DELIVERY, adminFeeToBuyer: true, adminRecover: true }, refund: 10000 },
    { in: { paid: 100, gatewayFee: 20, deliverySpent: 500 }, refund: 0 },
  ];
  for (const c of cases) for (const reason of paidReasons) {
    const b = refundBreakdown({ ...c.in, reason });
    const what = `${reason} ${JSON.stringify(c.in)}`;
    // CEO, 20 Dec 2026: when the seller cancels, the buyer gets the fee back and Cleer absorbs it.
    // The seller's own cancellation, and a rider's second trip that never happened (the buyer's extra, in full).
    const feeBack = reason === 'SELLER_CANCEL' || reason === 'TRIP_NOT_MADE';
    assert.equal(b.refund, feeBack ? Math.max(0, c.refund + (c.refund > 0 || c.in.paid > (c.in.deliverySpent ?? 0) ? c.in.gatewayFee : 0)) : c.refund, what);
    assert.equal(b.recoverFromSeller, 0, what);
    assert.equal(b.feeToBuyer, feeBack, what);
    assert.equal(b.feeKept, feeBack ? 0 : c.in.gatewayFee, what);
    assert.equal(b.deliveryKept, c.in.deliverySpent ?? 0, what);
  }
  for (const reason of Object.keys(FEE_POLICY) as (keyof typeof FEE_POLICY)[]) {
    assert.deepEqual([FEE_POLICY[reason].feeToBuyer, FEE_POLICY[reason].recoverFromSeller], [reason === 'SELLER_CANCEL' || reason === 'TRIP_NOT_MADE', false], reason);
  }
});

test('cancelled before any courier was booked: the delivery fee goes back with the rest', async () => {
  const a = seed({ status: 'FUNDED', deliveryFeeState: 'QUOTED' });
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  const cancelled = { ...a, status: 'CANCELLED', cancelReason: 'MUTUAL' };
  await refunds(stream(a, cancelled), {} as any, () => {});
  assert.equal(refunded(flw), PAID - FEE);
});

test('people sharing a payout share the item, not the courier fee', () => {
  const parts = collaboratorPayoutAmounts({ amount: TOTAL, deliveryFee: DELIVERY, feeBearer: 'SENDER', recipientId: 'seller', senderId: 'buyer', collaboratorPayoutPlan: JSON.stringify([{ id: 'helper', name: 'Helper', percent: 25 }]) });
  assert.equal(parts.length, 2);
  assert.equal(parts.reduce((s: number, p: any) => s + p.amount, 0), ITEM);
});

test('nothing is left for Cleer to cover on any ending', () => {
  for (const feeBearer of ['SENDER', 'SPLIT', 'RECIPIENT']) {
    const shares = feeShares(TOTAL, feeBearer, false), paid = TOTAL + shares.buyer, fee = shares.buyer + shares.seller;
    // Released with the courier used: buyer's payment = seller + courier + processor fee.
    assert.equal(Math.round((ITEM - shares.seller + DELIVERY + fee) * 100), Math.round(paid * 100), feeBearer);
    // Every refund ending: courier money already used is kept from the refund. The seller never owes it afterwards.
    for (const reason of ['MUTUAL', 'SELLER_CANCEL', 'SELLER_NO_DELIVERY', 'DISPUTE_BUYER', 'NOT_ACCEPTED', 'BUYER_BEFORE_ACCEPT', 'PROHIBITED', 'SELLER_DECLINED', 'STOCK_UNAVAILABLE', 'BOOKING_EXPIRED', 'RETAINER_EXPIRED'] as const) for (const spent of [0, DELIVERY]) {
      const plain = refundBreakdown({ paid, gatewayFee: shares.buyer, reason });
      const b = refundBreakdown({ paid, gatewayFee: shares.buyer, reason, deliverySpent: spent });
      assert.deepEqual([plain.recoverFromSeller, b.recoverFromSeller], [0, 0], `${feeBearer} ${reason} spent=${spent} seller owes nothing`);
      assert.equal(Math.round(b.deliveryKept * 100), spent * 100, `${feeBearer} ${reason} spent=${spent}`);
      assert.equal(Math.round((plain.refund - b.refund) * 100), Math.round(b.deliveryKept * 100), `${feeBearer} ${reason} refund`);
    }
  }
});

// ---- The seller's own rider paid from delivery money the buyer already paid (owner, 8 Dec 2026) ----
// The buyer paid ₦10,000 + ₦2,500 delivery. No courier was booked; the seller's rider did it for ₦2,000.
const RIDE = 'ride-fee-s1', RIDER_FEE = 2000;
function seedHeldRider(parent: Record<string, unknown> = {}, fee: Record<string, unknown> = {}) {
  seed({ deliveryFeeState: 'BOOKED', deliveryBookedPrice: RIDER_FEE, deliveryRiderFeeId: RIDE, activeShipmentId: 's1', ...parent });
  db.seed('Shipment', { id: 's1', agreementId: ID, method: 'RIDER', kind: 'RIDER', status: 'DELIVERED', orderedById: 'seller', riderUserId: 'rider', riderFeeAgreementId: RIDE, participants: ['buyer', 'seller'] });
  db.seed('DeliveryEvent', { id: 'e1', shipmentId: 's1', agreementId: ID, type: 'CODE_CONFIRMED', occurredAt: past });
  // The test bank answers one name for every account, so the rider shares the seller's.
  db.seed('User', { id: 'rider', firstName: 'Seller', lastName: 'Person', accountStatus: 'ACTIVE', isPhoneVerified: true, kycTier: 'NIN' });
  db.seed('PayoutDestination', { accountNumber: '0987654321', bankCode: '044', accountName: 'Seller Person', userId: 'rider', currency: 'NGN' });
  db.seed('Agreement', {
    id: RIDE, shortCode: 'RIDE-1', amount: RIDER_FEE, currency: 'NGN', status: 'PROCESSING_RELEASE', releaseEligibleAt: past, acceptedAt: past,
    serviceKind: 'RIDER_DELIVERY', riderFeeSource: 'HELD_DELIVERY', deliveryParentAgreementId: ID, deliveryShipmentId: 's1', disbursementType: 'ONE_TIME',
    senderId: 'seller', recipientId: 'rider', initiatorRole: 'SENDER', initiatorId: 'seller', participants: ['seller', 'rider'], feeBearer: 'SENDER',
    recipientAccountNumber: '0987654321', recipientBankCode: '044', ...fee,
  });
}
const sentTo = (flw: any, account: string) => flw.transfers.filter((t: any) => JSON.stringify(t).includes(account)).reduce((s: number, t: any) => s + t.payment_instruction.amount.value, 0);

test('held delivery money: the seller gets the item, the rider their fee, the buyer the rest; it adds up to what was paid in', async () => {
  seedHeldRider();
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  await payouts({}); await payouts({});
  assert.equal(sentTo(flw, '0123456789'), ITEM, 'the seller is paid the item only');
  assert.equal(sentTo(flw, '0987654321'), RIDER_FEE, 'the rider is paid from the buyer’s delivery money');
  assert.equal(refunded(flw), DELIVERY - RIDER_FEE, 'what the rider did not need goes back to the buyer');
  assert.equal(sent(flw) + refunded(flw), TOTAL, 'nothing is left over and nothing is added by Cleer');
  assert.equal(db.rows('Payout').filter((p: any) => p.agreementId === RIDE).length, 1);
  // A second run pays nobody again.
  await payouts({});
  assert.equal(sent(flw) + refunded(flw), TOTAL);
});

test('held delivery money: a fee the item deal has not set money aside for is never paid out', async () => {
  for (const parent of [{ deliveryRiderFeeId: null }, { deliveryRiderFeeId: 'ride-fee-other' }, { deliveryBookedPrice: 1500 }, { deliveryFeeState: 'QUOTED', deliveryBookedPrice: null }]) {
    seedHeldRider(parent);
    const flw = installFlutterwave({ charges: { chg_1: charge } });
    await payouts({}); await payouts({});
    assert.equal(sentTo(flw, '0987654321'), 0, JSON.stringify(parent));
    assert.equal(db.rows('Payout').filter((p: any) => p.agreementId === RIDE).length, 0, JSON.stringify(parent));
  }
});

test('held delivery money: a fee larger than the delivery money, or with no verified payment behind the item deal, is never paid out', async () => {
  seedHeldRider({ deliveryBookedPrice: 3000 }, { amount: 3000 });
  let flw = installFlutterwave({ charges: { chg_1: charge } });
  await payouts({}); await payouts({});
  assert.equal(sentTo(flw, '0987654321'), 0, 'more than the buyer paid for delivery');
  seedHeldRider();
  flw = installFlutterwave({ charges: {} });
  await payouts({}); await payouts({});
  assert.equal(sent(flw), 0, 'no verified payment: nobody is paid');
});

test('held delivery money: if the buyer’s payment has already gone back to them, the rider payout stops for staff', async () => {
  seedHeldRider({ status: 'CANCELLED' });
  db.seed('Refund', { id: 'r-all', agreementId: ID, amount: PAID - FEE, status: 'SUCCESSFUL', chargeId: 'chg_1' });
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  await payouts({}); await payouts({});
  assert.equal(sentTo(flw, '0987654321'), 0);
});
