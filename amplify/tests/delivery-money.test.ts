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
const ITEM = 10000, DELIVERY = 2500, TOTAL = 12500, FEE = 250, PAID = 12750;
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

test('seller at fault after the courier collected: buyer refunded in full and the seller owes the fee and the delivery', async () => {
  const a = seed({ status: 'IN_PROGRESS' });
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  const cancelled = { ...a, status: 'CANCELLED', cancelReason: 'SELLER_NO_DELIVERY' };
  await refunds(stream(a, cancelled), {} as any, () => {});
  assert.equal(refunded(flw), PAID);
  assert.equal(db.rows('FeeRecovery')[0].amount, FEE + DELIVERY);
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
    // Every refund ending: courier money already used is paid by the buyer (kept from the refund) or owed by the seller.
    for (const reason of ['MUTUAL', 'SELLER_CANCEL', 'SELLER_NO_DELIVERY', 'DISPUTE_BUYER', 'NOT_ACCEPTED', 'BUYER_BEFORE_ACCEPT', 'PROHIBITED', 'SELLER_DECLINED', 'STOCK_UNAVAILABLE', 'BOOKING_EXPIRED', 'RETAINER_EXPIRED'] as const) for (const spent of [0, DELIVERY]) {
      const plain = refundBreakdown({ paid, gatewayFee: shares.buyer, reason });
      const b = refundBreakdown({ paid, gatewayFee: shares.buyer, reason, deliverySpent: spent });
      const sellerOwesForDelivery = b.recoverFromSeller - plain.recoverFromSeller;
      assert.equal(Math.round((b.deliveryKept + sellerOwesForDelivery) * 100), spent * 100, `${feeBearer} ${reason} spent=${spent}`);
      assert.equal(Math.round((plain.refund - b.refund) * 100), Math.round(b.deliveryKept * 100), `${feeBearer} ${reason} refund`);
    }
  }
});
