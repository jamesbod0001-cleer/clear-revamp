import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';

// Price-rise top-ups, courier surcharges, bank send costs and paused deadlines. In every case the cost lands on the
// buyer or the seller and nothing is left for Cleer to cover.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const client = db.client();
const { handler: delivery } = await import('../functions/delivery-action/handler');
const { handler: payouts } = await import('../functions/process-payouts/handler');
const { advanceTopUps, requestTopUp } = await import('../functions/shared/delivery-topup');
const { recordDeliveryCharge, buyerChargesOf } = await import('../functions/shared/delivery-charges');
const { pausedDeadline, dealStates } = await import('../functions/shared/non-delivery-days');
const { refundBreakdown } = await import('../functions/shared/rules');

const call = async (action: string, payload: any = {}, sub = 'buyer', agreementId = 'a') =>
  JSON.parse(await Promise.resolve(delivery({ identity: { sub }, arguments: { agreementId, action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})) as string);
const pickup = { name: 'Ada Stores', address: '12 Allen Avenue, Ikeja', state: 'Lagos', phone: '+2348012345678' };
const dropoff = { name: 'Buyer Person', address: '5 Bode Thomas Street, Surulere', state: 'Lagos', phone: '08098765432' };
const agreement = () => db.table('Agreement').get('a')!;
const DAY = 86_400_000, at = (s: string) => Date.parse(s);

beforeEach(() => {
  db.tables.clear();
  // The bank transfer charge is off unless a test sets it; its tiers are tested in send-cost.test.ts.
  process.env.REFUND_SEND_COST_NGN = '0';
  process.env.PAYOUT_SEND_COST_NGN = '0';
  db.seed('User', { id: 'buyer', identityId: 'buyer-storage', firstName: 'Buyer', lastName: 'Person', phoneNumber: '+234' });
  db.seed('User', { id: 'seller', identityId: 'seller-storage', firstName: 'Seller', lastName: 'Person', accountStatus: 'ACTIVE' });
  db.seed('Storefront', { id: 'shop', ownerId: 'seller', status: 'LIVE', pickupPlace: JSON.stringify(pickup), courierReady: true });
  db.seed('Listing', { id: 'l1', storefrontId: 'shop', ownerId: 'seller', title: 'Shoes', price: 10000, category: 'physical_goods', active: true, deliveryMethods: ['COURIER'], weightKg: 1.5 });
  db.seed('Agreement', { id: 'a', shortCode: 'AAAA-BBBB', amount: 10000, currency: 'NGN', category: 'physical_goods', disbursementType: 'ONE_TIME', status: 'AWAITING_FUNDING', senderId: 'buyer', recipientId: 'seller',
    participants: ['buyer', 'seller'], storefrontListingId: 'l1', storefrontQuantity: 1, recipientAccountNumber: '0123456789', recipientBankCode: '058' });
});

/** A paid deal where the buyer's delivery money is ₦`short` less than today's price for the courier they chose. */
async function priceRose(short = 500) {
  const q = (await call('prequote', { listingId: 'l1', quantity: 1, dropoff }, 'buyer', '-')).quotes[0];
  await call('selectQuote', { quoteToken: q.quoteToken });
  db.seed('Agreement', { ...agreement(), status: 'FUNDED', deliveryFee: q.price - short, amount: 10000 + q.price - short });
  const options = await call('paidCourierOptions', {}, 'seller');
  return { paid: q.price - short, dearer: options.quotes.find((o: any) => !o.withinPaid) };
}

/**
 * An extra delivery amount the seller asked the buyer for before the price was fixed for the buyer. New ones are refused,
 * but those already made must still run their course, so the tests below make one the way the old request did.
 */
async function earlierTopUp(amount = 500) {
  const t = await requestTopUp(client, agreement(), 'seller', amount, 'courier');
  return { deliveryTopUp: { id: t.id as string, amount: t.amount as number, status: t.status as string } };
}

test('the delivery price is fixed for the buyer: when prices rise the seller cannot ask the buyer for the difference', async () => {
  const { dearer } = await priceRose(500);
  assert.ok(dearer, 'today’s price is above what the buyer paid');
  await assert.rejects(call('requestTopUp', { quoteToken: dearer.quoteToken }, 'buyer'), /FORBIDDEN/);
  await assert.rejects(call('requestTopUp', { quoteToken: dearer.quoteToken }, 'seller'), /DELIVERY_PRICE_FIXED\|The delivery price was fixed for the buyer\. Pay the difference or choose another courier\./);
  assert.equal(agreement().deliveryTopUpAgreementId ?? null, null, 'no request was made');
  assert.equal((await call('get', {}, 'buyer')).deliveryTopUp ?? null, null);
  // The seller's two ways forward still work: pay the difference themselves, or book what the buyer's money covers.
  await assert.rejects(call('bookCourier', { quoteToken: dearer.quoteToken }, 'seller'), /DELIVERY_PAYMENT_REQUIRED/);
  const { sellerPayment } = await call('requestSellerPayment', { quoteToken: dearer.quoteToken }, 'seller');
  assert.equal(sellerPayment.amount, 500);
});

test('a request made before that rule is still shown to the buyer, who can pay it or decline it', async () => {
  const { dearer } = await priceRose(500);
  const r = await earlierTopUp();
  assert.equal(r.deliveryTopUp.amount, 500);
  const child = db.table('Agreement').get(r.deliveryTopUp.id)!;
  assert.deepEqual([child.senderId, child.recipientId, child.status, child.serviceKind, child.deliveryParentAgreementId, child.amount], ['buyer', 'seller', 'AWAITING_FUNDING', 'DELIVERY_TOPUP', 'a', 500]);
  assert.equal((await call('get', {}, 'buyer')).deliveryTopUp.amount, 500);
  // Until it is paid, the dearer courier still needs the seller's own agreement to pay.
  await assert.rejects(call('bookCourier', { quoteToken: dearer.quoteToken }, 'seller'), /DELIVERY_PAYMENT_REQUIRED/);
  await call('declineTopUp', {}, 'buyer');
  assert.equal(db.table('Agreement').get(r.deliveryTopUp.id)!.status, 'CANCELLED');
});

test('a difference under ₦100 was never worth a second payment', async () => {
  await priceRose(60);
  await assert.rejects(earlierTopUp(60), /TOPUP_TOO_SMALL/);
});

test('once the buyer pays the extra, the seller books; the extra reaches the seller only when the item deal is released', async () => {
  const { dearer } = await priceRose(500);
  const { deliveryTopUp } = await earlierTopUp();
  db.seed('Agreement', { ...db.table('Agreement').get(deliveryTopUp.id)!, status: 'FUNDED' });
  const again = (await call('paidCourierOptions', {}, 'seller')).quotes.find((o: any) => o.provider === dearer.provider && o.serviceName === dearer.serviceName);
  await call('bookCourier', { quoteToken: again.quoteToken }, 'seller'); // no extra payment needed from the seller
  assert.equal(agreement().deliveryTopUpUsed, true);
  // The buyer's extra is spent on the courier at booking. Nothing is taken from the seller's payout and Cleer carries nothing.
  assert.equal(db.rows('FeeRecovery').length, 0);
  assert.deepEqual([db.table('Agreement').get(deliveryTopUp.id)!.deliveryFeeState, db.table('Agreement').get(deliveryTopUp.id)!.deliveryBookedPrice], ['BOOKED', 500]);
  await advanceTopUps(client);
  assert.equal(db.table('Agreement').get(deliveryTopUp.id)!.status, 'FUNDED'); // the item deal is not released yet
  db.seed('Agreement', { ...agreement(), status: 'RELEASED' });
  await advanceTopUps(client);
  // Closed with what the courier used kept for the courier; there is nothing left to return.
  const child = db.table('Agreement').get(deliveryTopUp.id)!;
  assert.deepEqual([child.status, child.cancelReason], ['CANCELLED', 'MUTUAL']);
});

test('if the courier needs less than the buyer added, the courier gets exactly what was needed and the buyer the rest, to the kobo', async () => {
  const { useTopUp } = await import('../functions/shared/delivery-topup');
  const { itemAmountOf, deliveryFeeOf, deliverySpentOf } = await import('../functions/shared/rules');
  const { dearer } = await priceRose(500);
  const { deliveryTopUp } = await earlierTopUp();
  db.seed('Agreement', { ...db.table('Agreement').get(deliveryTopUp.id)!, status: 'FUNDED' });
  // The price fell back a little before booking: only ₦333.33 of the ₦500 is needed.
  assert.equal(await useTopUp(client, agreement(), 333.33), 333.33);
  const child = db.table('Agreement').get(deliveryTopUp.id)!;
  assert.equal(itemAmountOf(child), 0);                                   // nothing for the seller: it is delivery money
  assert.equal(deliverySpentOf(child), 333.33);                           // spent on the courier
  assert.equal(Math.round((deliveryFeeOf(child) - deliverySpentOf(child)) * 100), 16667); // returned to the buyer, to the kobo
  assert.equal(Math.round(deliveryFeeOf(child) * 100), 50000);
  assert.equal(child.statusReason ?? null, null); // no percentage split, so nothing is rounded
});

test('an extra payment that was never used goes back to the buyer in full, at the seller’s cost', async () => {
  const { dearer } = await priceRose(500);
  const { deliveryTopUp } = await earlierTopUp();
  db.seed('Agreement', { ...db.table('Agreement').get(deliveryTopUp.id)!, status: 'FUNDED' });
  db.seed('Agreement', { ...agreement(), status: 'RELEASED' }); // released without that courier ever being booked
  await advanceTopUps(client);
  const child = db.table('Agreement').get(deliveryTopUp.id)!;
  assert.deepEqual([child.status, child.cancelReason], ['CANCELLED', 'SELLER_CANCEL']);
});

/** The buyer paid ₦500 extra and the seller booked the dearer courier with it. */
async function bookedWithTopUp() {
  const { dearer } = await priceRose(500);
  const { deliveryTopUp } = await earlierTopUp();
  db.seed('Agreement', { ...db.table('Agreement').get(deliveryTopUp.id)!, status: 'FUNDED' });
  const again = (await call('paidCourierOptions', {}, 'seller')).quotes.find((o: any) => o.provider === dearer.provider && o.serviceName === dearer.serviceName);
  await call('bookCourier', { quoteToken: again.quoteToken }, 'seller');
  return { topUpId: deliveryTopUp.id as string, dearer };
}

test('cancelling the dearer courier before pickup frees the buyer’s extra: unused, it goes back to the buyer, not to the seller', async () => {
  const { topUpId } = await bookedWithTopUp();
  assert.equal(agreement().deliveryTopUpUsed, true);
  await call('cancel', {}, 'seller');
  assert.deepEqual([agreement().deliveryFeeState, agreement().deliveryTopUpUsed], ['QUOTED', false]);
  assert.equal(db.rows('FeeRecovery').length, 0);
  // The seller sends it another way that needs none of the extra, and the item deal is released.
  db.seed('Agreement', { ...agreement(), status: 'RELEASED' });
  await advanceTopUps(client);
  const child = db.table('Agreement').get(topUpId)!;
  assert.deepEqual([child.status, child.cancelReason], ['CANCELLED', 'SELLER_CANCEL']);
});

test('after that cancellation the extra counts again, so the seller can rebook the dearer courier without paying twice', async () => {
  const { topUpId, dearer } = await bookedWithTopUp();
  await call('cancel', {}, 'seller');
  const again = (await call('paidCourierOptions', {}, 'seller')).quotes.find((o: any) => o.provider === dearer.provider && o.serviceName === dearer.serviceName);
  await call('bookCourier', { quoteToken: again.quoteToken }, 'seller'); // covered: no payment needed from the seller
  assert.equal(agreement().deliveryTopUpUsed, true);
  assert.equal(db.rows('FeeRecovery').length, 0);
  db.seed('Agreement', { ...agreement(), status: 'RELEASED' });
  await advanceTopUps(client);
  assert.deepEqual([db.table('Agreement').get(topUpId)!.status, db.table('Agreement').get(topUpId)!.cancelReason], ['CANCELLED', 'MUTUAL']);
});

test('a part of the extra set aside for the buyer by a cancelled booking does not carry over to the next booking', async () => {
  const { useTopUp, releaseTopUp } = await import('../functions/shared/delivery-topup');
  const { deliverySpentOf } = await import('../functions/shared/rules');
  const { dearer } = await priceRose(500);
  const { deliveryTopUp } = await earlierTopUp();
  db.seed('Agreement', { ...db.table('Agreement').get(deliveryTopUp.id)!, status: 'FUNDED' });
  await useTopUp(client, agreement(), 300);
  assert.equal(deliverySpentOf(db.table('Agreement').get(deliveryTopUp.id)!), 300);
  assert.equal(await releaseTopUp(client, agreement()), true);
  assert.equal(agreement().deliveryTopUpUsed, false);
  assert.equal(deliverySpentOf(db.table('Agreement').get(deliveryTopUp.id)!), 0, 'unused again');
  await useTopUp(client, agreement(), 500);
  assert.equal(deliverySpentOf(db.table('Agreement').get(deliveryTopUp.id)!), 500); // all of it spent this time
});

test('cancelling a courier the seller paid for alone gives back none of the buyer’s delivery money or extra', async () => {
  const { topUpId } = await bookedWithTopUp();
  // The first courier had already collected: it can no longer be cancelled, and nothing changes.
  const first = db.table('Shipment').get(agreement().activeShipmentId)!;
  db.seed('Shipment', { ...first, status: 'PICKED_UP' });
  await assert.rejects(call('cancel', {}, 'seller'), /MUST_DISPUTE/);
  assert.equal(db.table('Shipment').get(first.id)!.status, 'PICKED_UP');
  // The courier then reports it failed. Its cost was spent and nothing comes back.
  db.seed('Shipment', { ...first, status: 'FAILED' });
  assert.deepEqual([agreement().deliveryFeeState, agreement().deliveryTopUpUsed], ['BOOKED', true]);
  // A second courier, paid wholly by the seller up front, is booked and cancelled in time.
  const q = (await call('quotes', { pickup, dropoff }, 'seller')).quotes[0];
  await assert.rejects(call('bookCourier', { quoteToken: q.quoteToken }, 'seller'), /DELIVERY_PAYMENT_REQUIRED/);
  const { sellerPayment } = await call('requestSellerPayment', { quoteToken: q.quoteToken }, 'seller');
  db.seed('Agreement', { ...db.table('Agreement').get(sellerPayment.id)!, status: 'FUNDED' });
  await call('bookCourier', { quoteToken: q.quoteToken }, 'seller');
  await call('cancel', {}, 'seller');
  assert.deepEqual([agreement().deliveryFeeState, agreement().deliveryTopUpUsed], ['BOOKED', true], 'the buyer’s money spent on the first courier stays spent');
  assert.equal(agreement().deliverySellerPaymentUsed, false, 'the seller’s payment is unused again');
  assert.equal(db.table('Agreement').get(sellerPayment.id)!.deliveryFeeState, 'QUOTED');
  assert.equal(db.rows('FeeRecovery').length, 0);
  assert.equal(db.table('Agreement').get(topUpId)!.status, 'FUNDED');
});

test('when the record of who paid for the courier cannot be read, the cancel is refused and nothing changes', async () => {
  await bookedWithTopUp();
  const before = JSON.stringify([agreement(), db.rows('Shipment'), db.rows('FeeRecovery')]);
  const fake = (globalThis as any).__fakeClient, models = fake.models;
  fake.models = new Proxy(models, { get: (t, name: string) => name !== 'FeeRecovery' ? t[name]
    : new Proxy(t[name], { get: (m, k: string) => k === 'get' ? async () => ({ data: null, errors: [{ message: 'timeout' }] }) : m[k] }) });
  try {
    await assert.rejects(call('cancel', {}, 'seller'), /TRY_AGAIN\|We could not cancel this delivery just now\. Nothing has changed\. Please try again\./);
  } finally { fake.models = models; }
  assert.equal(JSON.stringify([agreement(), db.rows('Shipment'), db.rows('FeeRecovery')]), before, 'the booking, the delivery money and the extra are untouched');
  // Once the record can be read again the cancel goes through as usual.
  await call('cancel', {}, 'seller');
  assert.deepEqual([agreement().deliveryFeeState, agreement().deliveryTopUpUsed], ['QUOTED', false]);
});

test('shop staff with the Shipping role can book the courier the buyer paid for, but cannot ask for more money or cancel', async () => {
  db.seed('User', { id: 'kemi', identityId: 'kemi-storage', firstName: 'Kemi', phoneNumber: '+2348030000002' });
  db.seed('StoreStaff', { id: 'st1', storefrontId: 'shop', ownerId: 'seller', staffUserId: 'kemi', role: 'SHIPPING', status: 'ACTIVE' });
  const { paid, dearer } = await priceRose(500);
  // Staff cannot read the deal, so the delivery reply tells the form what the buyer paid for a courier.
  assert.equal((await call('get', {}, 'kemi')).paidDeliveryFee, paid);
  const options = await call('paidCourierOptions', {}, 'kemi');
  assert.equal(options.paid, paid);
  await assert.rejects(call('requestTopUp', { quoteToken: dearer.quoteToken }, 'kemi'), /Only the shop owner can do this/);
  db.seed('Agreement', { ...agreement(), deliveryFee: paid + 500, amount: 10000 + paid + 500 }); // the buyer's money covers today's price
  const covered = (await call('paidCourierOptions', {}, 'kemi')).quotes.find((o: any) => o.withinPaid);
  await call('bookCourier', { quoteToken: covered.quoteToken }, 'kemi');
  assert.equal(agreement().deliveryFeeState, 'BOOKED');
  assert.equal(db.rows('FeeRecovery').length, 0, 'nothing is taken from the owner');
  assert.equal((await call('get', {}, 'kemi')).paidDeliveryFee, 0, 'once booked, nothing is held for another courier');
  await assert.rejects(call('cancel', {}, 'kemi'), /Only the shop owner can do this/);
  // A Manager can do the same; a removed one can't.
  db.seed('StoreStaff', { ...db.table('StoreStaff').get('st1')!, role: 'LISTINGS' });
  assert.ok(await call('get', {}, 'kemi'));
  db.seed('StoreStaff', { ...db.table('StoreStaff').get('st1')!, status: 'REMOVED' });
  await assert.rejects(call('get', {}, 'kemi'), /no longer on this shop’s team/);
});

test('an unpaid request disappears when the item deal ends or is replaced', async () => {
  await priceRose(500);
  const first = (await earlierTopUp()).deliveryTopUp;
  const second = (await earlierTopUp()).deliveryTopUp;
  assert.notEqual(first.id, second.id);
  assert.equal(db.table('Agreement').get(first.id)!.status, 'CANCELLED');
  db.seed('Agreement', { ...agreement(), status: 'CANCELLED', cancelReason: 'MUTUAL' });
  await advanceTopUps(client);
  assert.equal(db.table('Agreement').get(second.id)!.status, 'CANCELLED');
});

const shipment = { id: 's1', agreementId: 'a', method: 'COURIER', status: 'IN_TRANSIT' };

test('a re-weigh or wasted trip is owed by the seller; a second attempt or return by the buyer; never twice', async () => {
  const a = agreement();
  const seller = await recordDeliveryCharge(client, { agreement: a, shipment, kind: 'REWEIGH', amount: 800, ref: 'WB-1001' });
  assert.equal(seller.payer, 'SELLER');
  assert.deepEqual(db.rows('FeeRecovery').map(r => [r.sellerId, r.amount, r.reason, r.status]), [['seller', 800, 'DELIVERY_REWEIGH', 'OPEN']]);
  await assert.rejects(recordDeliveryCharge(client, { agreement: a, shipment, kind: 'REWEIGH', amount: 800, ref: 'WB-1001' }), /CHARGE_EXISTS/);
  const buyer = await recordDeliveryCharge(client, { agreement: agreement(), shipment, kind: 'REDELIVERY', amount: 1200, ref: 'WB-1002' });
  assert.equal(buyer.payer, 'BUYER');
  assert.equal(buyerChargesOf(agreement()), 1200);
  await assert.rejects(recordDeliveryCharge(client, { agreement: agreement(), shipment, kind: 'REDELIVERY', amount: 1200, ref: 'WB-1002' }), /CHARGE_EXISTS/);
  // Staff can put a return on the seller when the seller sent the wrong item.
  assert.equal((await recordDeliveryCharge(client, { agreement: agreement(), shipment, kind: 'RETURN', amount: 1500, payer: 'SELLER', ref: 'WB-1003' })).payer, 'SELLER');
  for (const bad of [{ kind: 'TIP', amount: 100, ref: 'WB-1' }, { kind: 'RETURN', amount: 0, ref: 'WB-1' }, { kind: 'RETURN', amount: 100, ref: '' }]) {
    await assert.rejects(recordDeliveryCharge(client, { agreement: agreement(), shipment, ...bad }), /INVALID_CHARGE/);
  }
});

test('a courier charge cannot be put on the seller once the deal’s money has gone out or the deal has ended', async () => {
  const reweigh = (ref: string) => recordDeliveryCharge(client, { agreement: agreement(), shipment, kind: 'REWEIGH', amount: 800, ref });
  const refused = /DEAL_SETTLED\|This deal’s money has already gone out, so the charge can’t be taken from it\. Ask the seller to pay the courier’s bill directly\./;
  for (const status of ['RELEASED', 'CANCELLED', 'REJECTED']) {
    db.seed('Agreement', { ...agreement(), status });
    await assert.rejects(reweigh(`WB-${status}`), refused, status);
  }
  db.seed('Agreement', { ...agreement(), status: 'PROCESSING_RELEASE' });
  for (const status of ['PENDING', 'SUCCESSFUL']) {
    db.seed('Payout', { id: 'p1', agreementId: 'a', status, amount: 10000 });
    await assert.rejects(reweigh(`WB-${status}`), refused, `payout ${status}`);
  }
  assert.equal(db.rows('FeeRecovery').length, 0, 'a refused charge records nothing');
  // The buyer's side is not affected by this check: their charge is still recorded against the deal.
  assert.equal((await recordDeliveryCharge(client, { agreement: agreement(), shipment, kind: 'REDELIVERY', amount: 300, ref: 'WB-B1' })).payer, 'BUYER');
  // A payout that failed, a stage payout, or another deal's payout has not sent this deal's final money.
  db.seed('Payout', { id: 'p1', agreementId: 'a', status: 'FAILED', amount: 10000 });
  db.seed('Payout', { id: 'p2', agreementId: 'a', status: 'SUCCESSFUL', amount: 2000, milestoneId: 'm1' });
  db.seed('Payout', { id: 'p3', agreementId: 'another-deal', status: 'SUCCESSFUL', amount: 10000 });
  assert.equal((await reweigh('WB-OPEN')).payer, 'SELLER');
  assert.deepEqual(db.rows('FeeRecovery').map(r => [r.id, r.agreementId, r.amount, r.status]), [['DCH-s1-REWEIGH-WB-OPEN', 'a', 800, 'OPEN']]);
});

test('a courier charge on the seller is taken from that deal’s own payout, once, and from no other deal', async () => {
  const flw = releasable({ deliveryFeeState: 'SPENT' });
  await recordDeliveryCharge(client, { agreement: agreement(), shipment, kind: 'REWEIGH', amount: 800, ref: 'WB-1001' });
  // The same seller's charge on a different deal is not this payout's to take.
  db.seed('FeeRecovery', { id: 'DCH-s9-REWEIGH-WB-9', sellerId: 'seller', sellerIds: ['seller'], agreementId: 'another-deal', amount: 400, reason: 'DELIVERY_REWEIGH', status: 'OPEN' });
  await payouts({});
  await payouts({});
  assert.equal(flw.refunds.length, 0);
  assert.deepEqual(flw.transfers.map((t: any) => t.payment_instruction.amount.value), [9200], 'the ₦10,000 item less the ₦800 re-weigh');
  assert.deepEqual(db.rows('FeeRecovery').map(r => [r.id, r.status, r.amount, r.recoveredOnPayoutId]),
    [['DCH-s1-REWEIGH-WB-1001', 'RECOVERED', 800, 'AGREEMENT:a'], ['DCH-s9-REWEIGH-WB-9', 'OPEN', 400, undefined]]);
  await assert.rejects(recordDeliveryCharge(client, { agreement: agreement(), shipment, kind: 'WASTED_TRIP', amount: 500, ref: 'WB-LATE' }), /DEAL_SETTLED/);
});

test('the buyer’s courier charges come out of a refund, and never make it negative', () => {
  const b = refundBreakdown({ paid: 12750, gatewayFee: 250, reason: 'MUTUAL', deliverySpent: 2500, buyerCharges: 1200 });
  assert.deepEqual([b.refund, b.deliveryKept, b.chargesKept], [12750 - 250 - 2500 - 1200, 2500, 1200]);
  assert.deepEqual((({ refund, chargesKept }) => [refund, chargesKept])(refundBreakdown({ paid: 1020, gatewayFee: 20, reason: 'MUTUAL', buyerCharges: 5000 })), [0, 1000]);
});

function releasable(extra: Record<string, unknown>) {
  db.seed('Agreement', { ...agreement(), amount: 12500, deliveryFee: 2500, deliveryFeeState: 'QUOTED', status: 'PROCESSING_RELEASE', releaseEligibleAt: new Date(Date.now() - 60_000).toISOString(), initiatorRole: 'SENDER', initiatorId: 'buyer', ...extra });
  db.seed('Transaction', { id: 't1', agreementId: 'a', reference: 'ref-a', flutterwaveId: 'chg_1', status: 'SUCCESSFUL', amount: 12750, gatewayFee: 250, owner: 'buyer' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', accountName: 'Seller Person', userId: 'seller', currency: 'NGN' });
  return installFlutterwave({ charges: { chg_1: { id: 'chg_1', status: 'succeeded', amount: 12750, currency: 'NGN', reference: 'ref-a', meta: { cleer_agreement_id: 'a' } } } });
}
const refunded = (flw: any) => flw.refunds.reduce((s: number, r: any) => s + r.amount, 0);

test('the bank’s charge for sending money back comes out of the money sent, not from Cleer', async () => {
  process.env.REFUND_SEND_COST_NGN = '50';
  const flw = releasable({});
  await payouts({});
  assert.equal(refunded(flw), 2450); // unused ₦2,500 delivery less the ₦50 it costs to send
  assert.equal(flw.transfers[0].payment_instruction.amount.value, 10000);
});

test('money that would cost more to send than it is worth is not sent', async () => {
  process.env.REFUND_SEND_COST_NGN = '50';
  const flw = releasable({ deliveryFeeState: 'BOOKED', deliveryBookedPrice: 2470 }); // ₦30 left over
  await payouts({});
  assert.equal(flw.refunds.length, 0);
  assert.equal(flw.transfers[0].payment_instruction.amount.value, 10000);
});

test('at release the buyer’s courier charges are taken from money returning to them, and the rest goes to staff once, not to a later payout', async () => {
  const flw = releasable({ deliveryChargesBuyer: 3000 });
  await payouts({});
  await payouts({});
  assert.equal(flw.refunds.length, 0); // the whole unused ₦2,500 went towards the ₦3,000 charge
  assert.equal(db.rows('FeeRecovery').length, 0, 'no debt is recorded against the buyer');
  assert.deepEqual(db.rows('ExceptionCase').filter(c => c.kind === 'FEE_RECOVERY').map(c => [c.id, c.status, c.userId, c.summary]),
    [['DCB-a', 'OPEN', 'buyer', 'Courier charge of ₦500 on the buyer was not covered by this deal']]);
  assert.equal(db.table('Agreement').get('a')!.deliveryChargesTaken, 3000);
  assert.equal(flw.transfers.length, 1);
  assert.equal(flw.transfers[0].payment_instruction.amount.value, 10000); // the seller is unaffected
});

test('a deadline stops counting on days couriers are not moving, in the states the delivery touches', () => {
  const start = at('2026-12-20T09:00:00+01:00'), deadline = at('2026-12-27T09:00:00+01:00');
  const days = [{ date: '2026-12-25', state: '*' }, { date: '2026-12-26', state: '*' }, { date: '2026-12-21', state: 'Anambra' }, { date: '2027-01-01', state: '*' }];
  assert.equal(pausedDeadline(deadline, start, days, ['lagos']), deadline + 2 * DAY); // Christmas and Boxing Day
  assert.equal(pausedDeadline(deadline, start, days, ['Anambra']), deadline + 3 * DAY); // plus the sit-at-home Monday
  assert.equal(pausedDeadline(deadline, start, [], ['lagos']), deadline);
  // A day that only falls inside the window because an earlier one pushed the deadline still counts.
  assert.equal(pausedDeadline(at('2026-12-25T09:00:00+01:00'), start, [{ date: '2026-12-25', state: '*' }, { date: '2026-12-26', state: '*' }], []), at('2026-12-25T09:00:00+01:00') + 2 * DAY);
  // Only the part of a day inside the window counts when the window starts midway through it.
  assert.equal(pausedDeadline(at('2026-12-26T12:00:00+01:00'), at('2026-12-25T18:00:00+01:00'), [{ date: '2026-12-25', state: '*' }], []), at('2026-12-26T12:00:00+01:00') + 6 * 3_600_000);
  assert.deepEqual(dealStates({ deliveryQuote: JSON.stringify({ dropoff: { state: 'Lagos' } }) }, { pickup: JSON.stringify({ state: 'Ogun' }) }).sort(), ['lagos', 'ogun']);
});
