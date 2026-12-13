import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// The courier gaps from the walk-throughs: a second seller payment when the price rises again, asking the courier again
// when a price expired while someone paid, a failed parcel followed back to the seller, the buyer's courier fee going to
// a seller who used their own courier, and the practice courier moving on by itself.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const client = db.client();
const { handler: delivery } = await import('../functions/delivery-action/handler');
const { advanceSellerPayments } = await import('../functions/shared/delivery-seller-payment');
const { applyCourierStatus, syncTrackedShipments } = await import('../functions/shared/courier-status');
const { practiceTrack, PRACTICE_STEP_MIN } = await import('../functions/shared/providers/courier-provider');
const { signQuote, verifyQuote } = await import('../functions/shared/courier-quote');

const call = async (action: string, payload: any = {}, sub = 'seller') =>
  JSON.parse(await Promise.resolve(delivery({ identity: { sub }, arguments: { agreementId: 'a', action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})) as string);
const pickup = { name: 'Shop', address: '12 Allen Avenue, Ikeja', state: 'Lagos' }, dropoff = { name: 'Buyer', address: '4 Admiralty Way, Lekki', state: 'Lagos', phone: '08000000001' };
const deal = () => db.table('Agreement').get('a')!;
const fundPayment = (id: string) => db.seed('Agreement', { ...db.table('Agreement').get(id)!, status: 'FUNDED' });

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', identityId: 'buyer-storage', phoneNumber: '+2348000000001' });
  db.seed('User', { id: 'seller', identityId: 'seller-storage', phoneNumber: '+2348000000002' });
  db.seed('Agreement', { id: 'a', shortCode: 'CLR1', amount: 50000, currency: 'NGN', category: 'physical_goods', disbursementType: 'ONE_TIME', senderId: 'buyer', recipientId: 'seller',
    participants: ['buyer', 'seller'], status: 'FUNDED', description: 'Phone', recipientAccountNumber: '0123456789', recipientBankCode: '058' });
});

test('when the price rises again after the seller paid, they pay only the difference, and both payments close properly', async () => {
  const quotes = (await call('quotes', { pickup, dropoff })).quotes;
  const cheap = quotes.reduce((x: any, y: any) => x.price < y.price ? x : y), dear = quotes.reduce((x: any, y: any) => x.price > y.price ? x : y);
  const first = (await call('requestSellerPayment', { quoteToken: cheap.quoteToken })).sellerPayment;
  fundPayment(first.id);
  // The dearer option: refused with the exact difference, then a second payment for only that.
  await assert.rejects(call('bookCourier', { quoteToken: dear.quoteToken }), /SELLER_PAYMENT_TOO_SMALL.*difference/);
  const second = (await call('requestSellerPayment', { quoteToken: dear.quoteToken })).sellerPayment;
  assert.equal(second.amount, dear.totalNgn - cheap.totalNgn);
  assert.deepEqual(deal().deliverySellerPaymentIds, [first.id, second.id]);
  fundPayment(second.id);
  assert.equal((await call('get')).sellerPayment.paidTotal, dear.totalNgn);
  await assert.rejects(call('requestSellerPayment', { quoteToken: dear.quoteToken }), /SELLER_PAYMENT_ALREADY_PAID/);
  await call('bookCourier', { quoteToken: dear.quoteToken });
  const [p1, p2] = [first.id, second.id].map(id => db.table('Agreement').get(id)!);
  assert.deepEqual([p1.deliveryFeeState, p1.deliveryBookedPrice, p2.deliveryFeeState, p2.deliveryBookedPrice], ['BOOKED', cheap.totalNgn, 'BOOKED', dear.totalNgn - cheap.totalNgn]);
  db.seed('Agreement', { ...deal(), status: 'RELEASED' });
  await advanceSellerPayments(client);
  for (const id of [first.id, second.id]) assert.deepEqual([db.table('Agreement').get(id)!.status, db.table('Agreement').get(id)!.cancelReason], ['CANCELLED', 'MUTUAL'], 'each closed once, spent part kept');
});

test('a price that ran out while the seller paid is asked again at booking and books if it is no higher', async () => {
  const q = (await call('quotes', { pickup, dropoff })).quotes[0];
  const pay = (await call('requestSellerPayment', { quoteToken: q.quoteToken })).sellerPayment;
  fundPayment(pay.id);
  const realNow = Date.now;
  Date.now = () => realNow() + 45 * 60_000;
  try { await call('bookCourier', { quoteToken: q.quoteToken }); } finally { Date.now = realNow; }
  assert.equal(db.rows('Shipment')[0].status, 'BOOKED');
  assert.equal(db.rows('Shipment')[0].quotedPrice, q.totalNgn);
});

test('an expired price without what is needed to ask again, or older than a day, still has to be fetched again', () => {
  const secret = 'k'.repeat(32), now = Date.now(), base = { a: 'a', s: 'seller', provider: 'mock', quoteId: 'q', price: 2000, pickup, dropoff };
  const old = signQuote(secret, base, null, now - 40 * 60_000);
  assert.throws(() => verifyQuote(secret, old, 'a', 'seller', now, true), /QUOTE_EXPIRED/);
  const full = signQuote(secret, { ...base, svc: 'Next-day van', w: 1, v: 50000 }, null, now - 40 * 60_000);
  assert.equal(verifyQuote(secret, full, 'a', 'seller', now, true).expired, true);
  assert.throws(() => verifyQuote(secret, full, 'a', 'seller', now), /QUOTE_EXPIRED/, 'only booking may re-ask');
  assert.throws(() => verifyQuote(secret, full, 'a', 'seller', now + 25 * 3_600_000, true), /QUOTE_EXPIRED/);
});

test('a failed parcel is followed until the courier says it is back with the seller; both are told once and no money moves', async () => {
  db.seed('Shipment', { id: 's1', agreementId: 'a', method: 'COURIER', provider: 'fez', providerRef: 'FZ1', status: 'FAILED', createdAt: new Date().toISOString(), participants: ['buyer', 'seller'] });
  db.seed('Agreement', { ...deal(), status: 'IN_PROGRESS', activeShipmentId: 's1', autoReleaseBlocked: true });
  let asked = 0;
  await syncTrackedShipments(client, 'fez', { track: async (ref: string) => { asked++; return { providerRef: ref, status: 'FAILED', returned: true, occurredAt: new Date().toISOString() }; } });
  assert.equal(asked, 1, 'failed parcels are still asked about');
  assert.ok(db.table('Shipment').get('s1')!.returnedAt);
  await applyCourierStatus(client, db.table('Shipment').get('s1'), 'fez', { providerRef: 'FZ1', status: 'FAILED', returned: true, occurredAt: new Date().toISOString() });
  assert.equal(db.rows('DeliveryEvent').filter((e: any) => e.type === 'RETURNED').length, 1);
  assert.equal(db.rows('Activity').filter((x: any) => x.heading === 'Parcel back with you').length, 1);
  assert.equal(db.rows('Activity').filter((x: any) => x.heading === 'Delivery failed. It went back to the seller').length, 1);
  assert.equal(deal().status, 'IN_PROGRESS', 'no release and no refund from this');
  await syncTrackedShipments(client, 'fez', { track: async () => { asked++; return null; } });
  assert.equal(asked, 1, 'once back, it is no longer asked about');
});

test('the practice courier steps on by itself, and a "return test" parcel fails and comes back', async () => {
  const t0 = Date.now() - 60 * 60_000, step = PRACTICE_STEP_MIN * 60_000;
  assert.equal(practiceTrack(`MOCK${t0}`, t0 + step / 2), null);
  assert.equal(practiceTrack(`MOCK${t0}`, t0 + step + 1)!.status, 'PICKED_UP');
  assert.equal(practiceTrack(`MOCK${t0}`, t0 + 9 * step)!.status, 'DELIVERED');
  assert.deepEqual([practiceTrack(`MOCK${t0}R`, t0 + 3 * step + 1)!.status, practiceTrack(`MOCK${t0}R`, t0 + 3 * step + 1)!.returned], ['FAILED', false]);
  assert.equal(practiceTrack(`MOCK${t0}R`, t0 + 5 * step + 1)!.returned, true);
  assert.equal(practiceTrack('FZ123'), null);
  db.seed('Shipment', { id: 's2', agreementId: 'a', method: 'COURIER', provider: 'mock', providerRef: `MOCK${Date.now() - 2 * step - 1000}`, status: 'BOOKED', createdAt: new Date().toISOString(), participants: ['buyer', 'seller'] });
  db.seed('Agreement', { ...deal(), status: 'IN_PROGRESS', activeShipmentId: 's2' });
  await syncTrackedShipments(client, 'mock', { track: async (ref: string) => practiceTrack(ref) }, 100, 'COURIER_PRACTICE');
  assert.equal(db.table('Shipment').get('s2')!.status, 'IN_TRANSIT');
});

test('a seller who sends it with their own courier gets the courier fee the buyer paid; a photo outside deliveries is refused', async () => {
  db.seed('Agreement', { ...deal(), amount: 52000, deliveryFee: 2000, deliveryFeeState: 'QUOTED' });
  await assert.rejects(call('attachDomesticTracking', { carrier: 'GIG', trackingNumber: 'GIG-12345', waybillPhotoKey: 'private/x.jpg' }), /INVALID_MEDIA_KEY/);
  await call('attachDomesticTracking', { carrier: 'GIG', trackingNumber: 'GIG-12345', waybillPhotoKey: 'deliveries/seller-storage/slip.jpg' });
  assert.equal(deal().deliveryFeeState, 'SELLER_SHIPS');
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'seller' && x.heading === 'Delivery fee is yours'));
  assert.deepEqual(db.rows('DeliveryEvent').find((e: any) => e.type === 'BOOKED')!.mediaKeys, ['deliveries/seller-storage/slip.jpg']);
});

test('testing: either side moves the practice courier one step at a time to delivered; no real courier has the step', async () => {
  db.seed('Shipment', { id: 's3', agreementId: 'a', method: 'COURIER', provider: 'mock', providerRef: `MOCK${Date.now()}`, status: 'BOOKED', createdAt: new Date().toISOString(), participants: ['buyer', 'seller'] });
  db.seed('Agreement', { ...deal(), status: 'IN_PROGRESS', activeShipmentId: 's3' });
  assert.ok((await call('get')).actions.includes('practiceStep'));
  assert.equal((await call('practiceStep')).status, 'PICKED_UP');
  assert.equal((await call('practiceStep', {}, 'buyer')).status, 'IN_TRANSIT');
  assert.equal((await call('practiceStep')).status, 'OUT_FOR_DELIVERY');
  assert.equal((await call('practiceStep')).status, 'DELIVERED');
  assert.equal(db.table('Shipment').get('s3')!.status, 'DELIVERED');
  // Delivered starts the buyer's check time, exactly as the timed steps do; there is no step after it.
  assert.equal(deal().status, 'READY_FOR_RELEASE');
  assert.ok(!(await call('get')).actions.includes('practiceStep'));
  await assert.rejects(call('practiceStep'), /NOT_ALLOWED|WRONG_STATUS|INVALID/);
  assert.deepEqual(db.rows('DeliveryEvent').filter((e: any) => e.shipmentId === 's3').map((e: any) => e.type), ['PICKED_UP', 'LOCATION', 'OUT_FOR_DELIVERY', 'DELIVERED']);

  // A courier booked for real never offers it.
  db.seed('Shipment', { id: 's4', agreementId: 'a', method: 'COURIER', provider: 'fez', providerRef: 'FZ1', status: 'BOOKED', createdAt: new Date().toISOString(), participants: ['buyer', 'seller'] });
  db.seed('Agreement', { ...deal(), status: 'IN_PROGRESS', activeShipmentId: 's4' });
  assert.ok(!(await call('get')).actions.includes('practiceStep'));
  await assert.rejects(call('practiceStep'));
});
