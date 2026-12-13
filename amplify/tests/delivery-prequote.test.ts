import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// A buyer sees courier prices before paying, picks one, and the deal's amount then includes it.
// The seller later books with that money; anything above it comes from the seller, never from Cleer.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/delivery-action/handler');
const { verifyPrequote, signPrequote, verifyQuote } = await import('../functions/shared/courier-quote');

const KEY = 'key'; // the signing key the test setup gives the function (test-support/stubs/env.ts)
const call = async (action: string, payload: any = {}, sub = 'buyer', agreementId = 'a') =>
  JSON.parse(await Promise.resolve(handler({ identity: { sub }, arguments: { agreementId, action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})) as string);
const pickup = { name: 'Ada Stores', address: '12 Allen Avenue, Ikeja', state: 'Lagos', phone: '+2348012345678' };
const dropoff = { name: 'Buyer Person', address: '5 Bode Thomas Street, Surulere, near the stadium', state: 'Lagos', phone: '08098765432' };

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', identityId: 'buyer-storage' });
  db.seed('User', { id: 'seller', identityId: 'seller-storage' });
  db.seed('Storefront', { id: 'shop', ownerId: 'seller', status: 'LIVE', pickupPlace: JSON.stringify(pickup), courierReady: true });
  db.seed('Listing', { id: 'l1', storefrontId: 'shop', ownerId: 'seller', title: 'Shoes', price: 10000, category: 'physical_goods', active: true, deliveryMethods: ['COURIER', 'MEETUP'], weightKg: 1.5 });
  db.seed('Agreement', { id: 'a', amount: 20000, currency: 'NGN', disbursementType: 'ONE_TIME', status: 'AWAITING_FUNDING', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], storefrontListingId: 'l1', storefrontQuantity: 2 });
});

const prices = (quantity = 2, who = 'buyer') => call('prequote', { listingId: 'l1', quantity, dropoff }, who, '-');

test('a buyer gets courier prices for a listing before any deal exists, without the seller address', async () => {
  const r = await prices();
  assert.ok(r.quotes.length > 0);
  assert.equal(r.itemNgn, 20000);
  for (const q of r.quotes) {
    assert.ok(q.price > 0 && q.provider && q.serviceName);
    const body = Buffer.from(String(q.quoteToken).split('.')[0], 'base64url').toString();
    assert.ok(!body.includes('Allen Avenue') && !body.includes('8012345678'), 'the token must not carry the pickup address or phone');
    const t = verifyPrequote(KEY, q.quoteToken);
    assert.equal(t.weightKg, 3); // 1.5 kg × 2
    assert.deepEqual([t.k, t.id, t.n, t.b, t.s], ['listing', 'l1', 2, 'buyer', 'seller']);
  }
});

test('no price is given when the shop has no pickup address, the listing has no weight, or the address is vague', async () => {
  await assert.rejects(call('prequote', { listingId: 'l1', quantity: 1, dropoff: { name: 'B', address: 'Lagos', state: 'Lagos', phone: '08098765432' } }, 'buyer', '-'), /INVALID_ADDRESS/);
  // A phone couriers cannot call (missing, or not Nigerian) is refused now, not at the seller's final tap.
  await assert.rejects(call('prequote', { listingId: 'l1', quantity: 1, dropoff: { ...dropoff, phone: '' } }, 'buyer', '-'), /INVALID_PHONE/);
  await assert.rejects(call('prequote', { listingId: 'l1', quantity: 1, dropoff: { ...dropoff, phone: '+14155550123' } }, 'buyer', '-'), /INVALID_PHONE/);
  await assert.rejects(call('prequote', { listingId: 'l1', quantity: 1, dropoff: { ...dropoff, state: 'Atlantis' } }, 'buyer', '-'), /INVALID_ADDRESS/);
  db.seed('Listing', { ...db.table('Listing').get('l1')!, weightKg: null });
  await assert.rejects(prices(), /COURIER_NOT_SET_UP/);
  db.seed('Listing', { ...db.table('Listing').get('l1')!, weightKg: 1.5 });
  db.seed('Storefront', { ...db.table('Storefront').get('shop')!, pickupPlace: null });
  await assert.rejects(prices(), /COURIER_NOT_SET_UP/);
});

test('a seller cannot price their own listing and an order over 50 kg is refused', async () => {
  await assert.rejects(prices(1, 'seller'), /OWN_LISTING/);
  await assert.rejects(prices(40), /TOO_HEAVY/);
});

test('choosing a price adds it to the deal once, and choosing again replaces it', async () => {
  const [first, second] = (await prices()).quotes.concat((await prices()).quotes);
  const r = await call('selectQuote', { quoteToken: first.quoteToken });
  assert.equal(r.deliveryFee, first.price);
  assert.equal(r.amount, 20000 + first.price);
  const a = db.table('Agreement').get('a')!;
  assert.deepEqual([a.amount, a.deliveryFee, a.deliveryFeeState, a.deliveryMethod], [20000 + first.price, first.price, 'QUOTED', 'COURIER']);
  await call('selectQuote', { quoteToken: second.quoteToken });
  assert.equal(db.table('Agreement').get('a')!.amount, 20000 + second.price); // not 20000 + first + second
  const cleared = await call('selectQuote', { clear: true });
  assert.equal(cleared.amount, 20000);
  assert.equal(db.table('Agreement').get('a')!.deliveryFee ?? null, null);
});

test('after the seller accepted the deal with courier delivery, the buyer cannot remove it, unless the seller changed the price', async () => {
  const [q] = (await prices()).quotes;
  await call('selectQuote', { quoteToken: q.quoteToken });
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, acceptedAt: '2026-12-03T00:10:54.489Z' });
  await assert.rejects(call('selectQuote', { clear: true }), /SELLER_ACCEPTED_DELIVERY/);
  assert.equal(db.table('Agreement').get('a')!.deliveryFee, q.price, 'courier delivery is still on the deal');
  // The seller corrected the parcel and the price went up: the buyer may say no to the new price.
  const a = db.table('Agreement').get('a')!;
  db.seed('Agreement', { ...a, deliveryQuote: JSON.stringify({ ...JSON.parse(a.deliveryQuote), changedBySeller: true }) });
  await call('selectQuote', { clear: true });
  const after = db.table('Agreement').get('a')!;
  assert.deepEqual([after.amount, after.deliveryFee ?? null, after.deliveryMethod ?? null], [20000, null, null]);
  assert.ok(db.rows('Activity').some((r: any) => r.userId === 'seller' && r.heading === 'Buyer declined the delivery price'), 'the seller is told');
});

test('a price cannot be used by someone else, for another quantity, after the pickup changes, when expired or when forged', async () => {
  const q = (await prices()).quotes[0];
  await assert.rejects(call('selectQuote', { quoteToken: q.quoteToken }, 'seller'), /NOT_FOUND/);
  const forOne = (await prices(1)).quotes[0];
  await assert.rejects(call('selectQuote', { quoteToken: forOne.quoteToken }), /QUOTE_INVALID/);
  await assert.rejects(call('selectQuote', { quoteToken: q.quoteToken.slice(0, -2) + 'xx' }), /QUOTE_INVALID/);
  const t = verifyPrequote(KEY, q.quoteToken);
  const { exp: _exp, v: _v, ...rest } = t;
  const old = signPrequote(KEY, rest, null, Date.now() - 31 * 60_000);
  await assert.rejects(call('selectQuote', { quoteToken: old }), /QUOTE_EXPIRED/);
  db.seed('Storefront', { ...db.table('Storefront').get('shop')!, pickupPlace: JSON.stringify({ ...pickup, address: '1 New Road, Lekki' }) });
  await assert.rejects(call('selectQuote', { quoteToken: q.quoteToken }), /QUOTE_EXPIRED/);
});

test('delivery cannot change once a payment has started or the deal is paid', async () => {
  const q = (await prices()).quotes[0];
  db.seed('Transaction', { id: 't1', agreementId: 'a', status: 'PENDING', amount: 20000 });
  await assert.rejects(call('selectQuote', { quoteToken: q.quoteToken }), /PAYMENT_STARTED/);
  db.tables.get('Transaction')?.clear();
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'FUNDED' });
  await assert.rejects(call('selectQuote', { quoteToken: q.quoteToken }), /TOO_LATE/);
});

async function paidDeal() {
  const q = (await prices()).quotes[0];
  await call('selectQuote', { quoteToken: q.quoteToken });
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'FUNDED' });
  return q;
}

test('the seller books the courier the buyer paid for, with nothing owed by anyone else', async () => {
  const q = await paidDeal();
  const options = await call('paidCourierOptions', {}, 'seller');
  assert.equal(options.paid, q.price);
  const same = options.quotes.find((o: any) => o.paidService);
  assert.ok(same && same.withinPaid);
  await call('bookCourier', { quoteToken: same.quoteToken }, 'seller');
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.deliveryFeeState, 'BOOKED');
  assert.equal(a.deliveryBookedPrice, q.price);
  assert.equal(db.rows('FeeRecovery').length, 0);
  // The delivery record keeps where it goes as an area only (the seller reads it), never the street or a phone number.
  const s = db.rows('Shipment')[0];
  assert.deepEqual(Object.keys(s.dropoff).sort(), ['name', 'state']);
  assert.deepEqual(Object.keys(s.pickup).sort(), ['address', 'name', 'state']);
});

/** The seller pays what the buyer's money does not cover, into Cleer, before the courier is booked. */
async function sellerPays(quoteToken: string) {
  const { sellerPayment } = await call('requestSellerPayment', { quoteToken }, 'seller');
  db.seed('Agreement', { ...db.table('Agreement').get(sellerPayment.id)!, status: 'FUNDED' });
  return db.table('Agreement').get(sellerPayment.id)!;
}

test('a dearer courier needs the seller to pay the difference first; nothing is booked on credit or taken from a payout', async () => {
  const q = await paidDeal();
  const options = await call('paidCourierOptions', {}, 'seller');
  const same = options.quotes.find((o: any) => o.paidService);
  // The buyer paid less than today's price: shrink what is held to force a difference.
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, deliveryFee: q.price - 300, amount: 20000 + q.price - 300 });
  await assert.rejects(call('bookCourier', { quoteToken: same.quoteToken }, 'seller'), /DELIVERY_PAYMENT_REQUIRED/);
  await assert.rejects(call('bookCourier', { quoteToken: same.quoteToken, acceptPayFromPayout: true }, 'seller'), /DELIVERY_PAYMENT_REQUIRED/, 'the old payout promise is not accepted');
  assert.equal(db.rows('Shipment').length, 0);
  const pay = await sellerPays(same.quoteToken);
  assert.deepEqual([pay.amount, pay.senderId, pay.serviceKind, pay.deliveryFee], [300, 'seller', 'DELIVERY_SELLER', 300]);
  await call('bookCourier', { quoteToken: same.quoteToken }, 'seller');
  assert.equal(db.rows('FeeRecovery').length, 0, 'no seller debt');
  const a = db.table('Agreement').get('a')!;
  assert.deepEqual([a.deliveryBookedPrice, a.deliverySellerPaymentUsed], [q.price - 300, true]);
  assert.deepEqual([db.table('Agreement').get(pay.id)!.deliveryFeeState, db.table('Agreement').get(pay.id)!.deliveryBookedPrice], ['BOOKED', 300]);
});

test('with no delivery paid by the buyer, the seller pays the whole courier price before booking', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'FUNDED' });
  const r = await call('quotes', { pickup, dropoff, weightKg: 2 }, 'seller');
  const q = r.quotes[0];
  await assert.rejects(call('bookCourier', { quoteToken: q.quoteToken }, 'seller'), /DELIVERY_PAYMENT_REQUIRED/);
  const pay = await sellerPays(q.quoteToken);
  assert.equal(pay.amount, verifyQuote(KEY, q.quoteToken, 'a', 'seller').price + (q.coverNgn ?? 0) + (q.markupNgn ?? 0));
  await call('bookCourier', { quoteToken: q.quoteToken }, 'seller');
  assert.equal(db.rows('FeeRecovery').length, 0);
});

test('cancelling before the courier collects gives the money back to whoever was paying', async () => {
  await paidDeal();
  const options = await call('paidCourierOptions', {}, 'seller');
  await call('bookCourier', { quoteToken: options.quotes.find((o: any) => o.paidService).quoteToken }, 'seller');
  await call('cancel', { reason: 'wrong day' }, 'seller');
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.deliveryFeeState, 'QUOTED');
  assert.equal(a.deliveryBookedPrice ?? null, null);
});

// ---------- deals that do not come from a shop: Send funds, invite links and payment links ----------

const goodsDeal = (extra: Record<string, unknown> = {}) => db.seed('Agreement', { id: 'g', shortCode: 'GOOD-0001', amount: 8000, currency: 'NGN', category: 'physical_goods', disbursementType: 'ONE_TIME',
  status: 'AWAITING_FUNDING', senderId: 'buyer', recipientId: 'seller', initiatorId: 'buyer', initiatorRole: 'SENDER', participants: ['buyer', 'seller'], description: 'Phone', ...extra });
const offer = { pickup, weightKg: 2, dimensions: { length: 30, width: 20, height: 10 } };

test('on a Send funds deal the seller says where to collect from, then the buyer sees prices and adds one', async () => {
  goodsDeal();
  await assert.rejects(call('prequote', { dropoff }, 'buyer', 'g'), /COURIER_NOT_SET_UP/); // nothing offered yet
  await assert.rejects(call('setPickup', offer, 'buyer', 'g'), /NOT_FOUND/);              // only the seller offers
  await assert.rejects(call('setPickup', { ...offer, pickup: { name: 'Shop', address: 'Ikeja' } }, 'seller', 'g'), /INVALID_PICKUP/);
  await assert.rejects(call('setPickup', { ...offer, weightKg: 80 }, 'seller', 'g'), /INVALID_PARCEL/);
  assert.deepEqual(await call('setPickup', offer, 'seller', 'g'), { courierOffered: true });
  const r = await call('prequote', { dropoff }, 'buyer', 'g');
  assert.ok(r.quotes.length > 0);
  assert.equal(r.itemNgn, 8000);
  const t = verifyPrequote(KEY, r.quotes[0].quoteToken);
  assert.deepEqual([t.k, t.id, t.b, t.s, t.weightKg], ['agreement', 'g', 'buyer', 'seller', 2]);
  const added = await call('selectQuote', { quoteToken: r.quotes[0].quoteToken }, 'buyer', 'g');
  assert.equal(added.amount, 8000 + r.quotes[0].price);
  // Once the buyer has a price from that address, the seller cannot move it under them.
  await assert.rejects(call('setPickup', offer, 'seller', 'g'), /QUOTE_CHOSEN/);
});

test('courier is only offered on one-off sales of goods, and only before payment', async () => {
  goodsDeal({ category: 'service_work' });
  await assert.rejects(call('setPickup', offer, 'seller', 'g'), /COURIER_NOT_OFFERED/);
  goodsDeal({ disbursementType: 'MILESTONES' });
  await assert.rejects(call('setPickup', offer, 'seller', 'g'), /COURIER_NOT_OFFERED/);
  goodsDeal({ status: 'FUNDED' });
  await assert.rejects(call('setPickup', offer, 'seller', 'g'), /TOO_LATE/);
  goodsDeal({ storefrontListingId: 'l1' });
  await assert.rejects(call('setPickup', offer, 'seller', 'g'), /USE_SHOP_PICKUP/);
  // Going abroad: the buyer gives the address first and the seller prices DHL, UPS or FedEx to it.
  goodsDeal({ goodsDestination: 'shippedAbroad' });
  await assert.rejects(call('setPickup', offer, 'seller', 'g'), /ABROAD_PRICED_AFTER_ADDRESS/);
  // Nothing was kept on the seller's account by the refused offer.
  assert.equal((await call('myPickup', {}, 'seller', '-')).saved ?? false, false);
  goodsDeal();
  await call('setPickup', offer, 'seller', 'g');
  assert.deepEqual(await call('setPickup', { clear: true }, 'seller', 'g'), { courierOffered: false });
  await assert.rejects(call('prequote', { dropoff }, 'buyer', 'g'), /COURIER_NOT_SET_UP/);
});

test('a buyer invited by a seller sees courier prices before accepting, and the price carries over when they accept', async () => {
  // The seller made the deal and sent the link; the buyer has not joined yet.
  goodsDeal({ status: 'AWAITING_RECIPIENT', senderId: null, initiatorId: 'seller', initiatorRole: 'RECIPIENT', participants: ['seller'] });
  await call('setPickup', offer, 'seller', 'g');
  const r = await call('prequote', { shortCode: 'GOOD-0001', dropoff }, 'buyer', '-');
  assert.ok(r.quotes.length > 0);
  await assert.rejects(call('prequote', { shortCode: 'GOOD-0001', dropoff }, 'seller', '-'), /NOT_FOUND/); // not their own deal
  await assert.rejects(call('prequote', { shortCode: 'NOPE-0000', dropoff }, 'buyer', '-'), /NOT_FOUND/);
  // A deal the seller made in the app is published already waiting for payment: it is priced the same way.
  db.seed('Agreement', { ...db.table('Agreement').get('g')!, status: 'AWAITING_FUNDING' });
  assert.ok((await call('prequote', { shortCode: 'GOOD-0001', dropoff }, 'buyer', '-')).quotes.length > 0);
  // Once a buyer has joined, the link no longer prices for anyone else.
  db.seed('User', { id: 'other', identityId: 'other-storage' });
  db.seed('Agreement', { ...db.table('Agreement').get('g')!, senderId: 'buyer', participants: ['seller', 'buyer'] });
  await assert.rejects(call('prequote', { shortCode: 'GOOD-0001', dropoff }, 'other', '-'), /NOT_FOUND/);
  db.seed('Agreement', { ...db.table('Agreement').get('g')!, status: 'AWAITING_RECIPIENT', senderId: null, participants: ['seller'] });
  // Not the buyer yet, so nothing can be added to the deal.
  await assert.rejects(call('selectQuote', { quoteToken: r.quotes[0].quoteToken }, 'buyer', 'g'), /NOT_FOUND/);
  // They accept: the same price is added.
  db.seed('Agreement', { ...db.table('Agreement').get('g')!, status: 'AWAITING_FUNDING', senderId: 'buyer', participants: ['seller', 'buyer'] });
  const added = await call('selectQuote', { quoteToken: r.quotes[0].quoteToken }, 'buyer', 'g');
  assert.equal(added.deliveryFee, r.quotes[0].price);
});

test('a link locked to one phone number gives prices to that number only', async () => {
  db.seed('User', { id: 'buyer', identityId: 'buyer-storage', phoneNumber: '+2348098765432' });
  db.seed('User', { id: 'other', identityId: 'other-storage', phoneNumber: '+2347000000000' });
  goodsDeal({ status: 'AWAITING_RECIPIENT', senderId: null, initiatorId: 'seller', initiatorRole: 'RECIPIENT', participants: ['seller'], linkLocked: true, invitedPhone: '+2348098765432' });
  await call('setPickup', offer, 'seller', 'g');
  assert.ok((await call('prequote', { shortCode: 'GOOD-0001', dropoff }, 'buyer', '-')).quotes.length > 0);
  await assert.rejects(call('prequote', { shortCode: 'GOOD-0001', dropoff }, 'other', '-'), /NOT_FOUND/);
  db.seed('Agreement', { ...db.table('Agreement').get('g')!, linkRevokedAt: new Date().toISOString() });
  await assert.rejects(call('prequote', { shortCode: 'GOOD-0001', dropoff }, 'buyer', '-'), /NOT_FOUND/);
});

test('a deal made from a payment link with courier delivery is priced from the link’s pickup and weight', async () => {
  // What growth-action copies onto the deal from the link when it has courier delivery.
  goodsDeal({ paymentLinkId: 'link1', deliveryPickup: JSON.stringify(pickup), deliveryParcel: JSON.stringify({ weightKg: 3 }) });
  const r = await call('prequote', { dropoff }, 'buyer', 'g');
  assert.equal(verifyPrequote(KEY, r.quotes[0].quoteToken).weightKg, 3);
  const body = Buffer.from(String(r.quotes[0].quoteToken).split('.')[0], 'base64url').toString();
  assert.ok(!body.includes('Allen Avenue'));
  await call('selectQuote', { quoteToken: r.quotes[0].quoteToken }, 'buyer', 'g');
  // After payment the seller books with the buyer's money, from the same pickup.
  db.seed('Agreement', { ...db.table('Agreement').get('g')!, status: 'FUNDED' });
  const options = await call('paidCourierOptions', {}, 'seller', 'g');
  assert.ok(options.quotes.some((o: any) => o.paidService && o.withinPaid));
});
