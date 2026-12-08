import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { signQuote, verifyQuote } from '../functions/shared/courier-quote';

process.env.RIDER_GATEWAY_URL = 'https://rider.example/';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/delivery-action/handler');
const call = (action: string, payload: any = {}, sub = 'seller') =>
  Promise.resolve(handler({ identity: { sub }, arguments: { agreementId: 'a', action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})).then(r => JSON.parse(r as string));
const pickup = { name: 'Shop', address: '12 Allen Ave, Ikeja', state: 'Lagos' }, dropoff = { name: 'Buyer', address: '4 Admiralty Way, Lekki', state: 'Lagos', phone: '+2348000000001' };

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', identityId: 'buyer-storage', phoneNumber: '+2348000000001' });
  db.seed('User', { id: 'seller', identityId: 'seller-storage', phoneNumber: '+2348000000002' });
  db.seed('Agreement', { id: 'a', shortCode: 'CLR1', amount: 50000, currency: 'NGN', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], status: 'FUNDED', description: 'Phone' });
});

test('courier booking uses the server-priced quote, not client-supplied price or addresses', async () => {
  const { quotes } = await call('quotes', { pickup, dropoff, weightKg: 2 });
  assert.ok(quotes.length > 0 && quotes.every((q: any) => typeof q.quoteToken === 'string'));
  const q = quotes[0];
  // The buyer paid nothing for delivery on this deal, so the seller pays the courier's price into Cleer before booking.
  await assert.rejects(call('bookCourier', { quoteToken: q.quoteToken }), /DELIVERY_PAYMENT_REQUIRED/);
  const { sellerPayment } = await call('requestSellerPayment', { quoteToken: q.quoteToken });
  db.seed('Agreement', { ...db.table('Agreement').get(sellerPayment.id)!, status: 'FUNDED' });
  await call('bookCourier', { quoteToken: q.quoteToken, price: 1, pickup: { name: 'Elsewhere' }, dropoff: { name: 'Elsewhere' } });
  const s = db.rows('Shipment')[0];
  assert.equal(s.quotedPrice, q.price);
  assert.equal(s.dropoff.address, dropoff.address);
  assert.equal(s.pickup.address, pickup.address);
});

test('a tampered, foreign or expired quote is refused before any booking', async () => {
  const { quotes } = await call('quotes', { pickup, dropoff });
  const [body, sig] = quotes[0].quoteToken.split('.');
  const forged = Buffer.from(JSON.stringify({ ...JSON.parse(Buffer.from(body, 'base64url').toString()), price: 1 })).toString('base64url');
  await assert.rejects(call('bookCourier', { quoteToken: `${forged}.${sig}` }), /QUOTE_INVALID/);
  await assert.rejects(call('bookCourier', {}), /QUOTE_REQUIRED/);
  await assert.rejects(call('quotes', { pickup, dropoff }, 'buyer'), /FORBIDDEN/);
  const other = signQuote('key', { a: 'other-agreement', s: 'seller', provider: 'mock', quoteId: 'q', price: 100, pickup, dropoff });
  await assert.rejects(call('bookCourier', { quoteToken: other }), /QUOTE_INVALID/);
  const old = signQuote('key', { a: 'a', s: 'seller', provider: 'mock', quoteId: 'q', price: 100, pickup, dropoff }, null, Date.now() - 3_600_000);
  await assert.rejects(call('bookCourier', { quoteToken: old }), /QUOTE_EXPIRED/);
  assert.equal(db.rows('Shipment').length, 0);
  assert.throws(() => verifyQuote('key', quotes[0].quoteToken, 'a', 'buyer'), /QUOTE_INVALID/);
});

test('a provider-side quote expiry shortens the booking window', () => {
  const t = signQuote('key', { a: 'a', s: 'seller', provider: 'mock', quoteId: 'q', price: 100, pickup, dropoff }, new Date(Date.now() - 1000).toISOString());
  assert.throws(() => verifyQuote('key', t, 'a', 'seller'), /QUOTE_EXPIRED/);
});

test('two simultaneous delivery bookings create exactly one shipment', async () => {
  const results = await Promise.allSettled([
    call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone: '+2348035551234' }),
    call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Ada', phone: '+2348035559999' }),
  ]);
  assert.equal(results.filter(r => r.status === 'fulfilled').length, 1);
  assert.match(String((results.find(r => r.status === 'rejected') as PromiseRejectedResult).reason), /CHANGED|SHIPMENT_EXISTS/);
  assert.equal(db.rows('Shipment').length, 1);
});

test('bus shipments require a waybill photo and sealed-package photo owned by the seller', async () => {
  const base = { busCompany: 'GUO', destinationPark: 'Jibowu', waybillNumber: 'WB123' };
  await assert.rejects(call('registerBus', base), /MISSING_FIELDS/);
  await assert.rejects(call('registerBus', { ...base, waybillPhotoKey: 'deliveries/seller-storage/a/wb.jpg' }), /PACKING_PHOTOS_REQUIRED/);
  await assert.rejects(call('registerBus', { ...base, waybillPhotoKey: 'deliveries/buyer-storage/a/wb.jpg', packingPhotoKeys: ['deliveries/seller-storage/a/p.jpg'] }), /INVALID_MEDIA_KEY/);
  // A listed company has park agents: the buyer needs that number when collecting.
  await assert.rejects(call('registerBus', { ...base, waybillPhotoKey: 'deliveries/seller-storage/a/wb.jpg', packingPhotoKeys: ['deliveries/seller-storage/a/p.jpg'] }), /AGENT_PHONE_REQUIRED/);
  const out = await call('registerBus', { ...base, agentPhone: '08031234567', collectorName: 'Tolu Ade', etaDays: 1, waybillPhotoKey: 'deliveries/seller-storage/a/wb.jpg', packingPhotoKeys: ['deliveries/seller-storage/a/p.jpg'] });
  assert.equal(out.shipment.status, 'IN_TRANSIT');
  const s = db.rows('Shipment')[0];
  assert.equal(s.busCollectorName, 'Tolu Ade');
  assert.ok(Date.parse(s.busExpectedAt) > Date.now() + 24 * 3600_000 && Date.parse(s.busExpectedAt) < Date.now() + 48 * 3600_000);
  const types = db.rows('DeliveryEvent').map(e => e.type);
  assert.deepEqual(types, ['PACKING_PHOTO', 'WAYBILL', 'DEPARTED']);
  // Once the parcel is on the bus nobody can cancel the delivery (that would let a buyer collect it and get a refund).
  await assert.rejects(call('cancel', {}, 'buyer'), /MUST_DISPUTE|NOT_ALLOWED|FORBIDDEN|TOO_LATE/);
});
