import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// Business tools → Delivery prices: a seller checks courier prices to any address before there is an order.
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler: delivery } = await import('../functions/delivery-action/handler');

const call = async (payload: any, sub = 'seller') =>
  JSON.parse(await Promise.resolve(delivery({ identity: { sub }, arguments: { agreementId: '-', action: 'priceCheck', payload: JSON.stringify(payload) } } as any, {} as any, () => {})) as string);
const dropoff = { address: '4 Admiralty Way, Lekki', state: 'Lagos' };
const pickup = { name: 'Shop', address: '12 Allen Avenue, Ikeja', state: 'Lagos', phone: '08000000002' };

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'seller', phoneNumber: '+2348000000002', courierPickup: JSON.stringify(pickup) });
  db.seed('User', { id: 'new', phoneNumber: '+2348000000003' });
});

test('prices from the saved pickup to an address with no buyer phone; nothing saved, no token to commit', async () => {
  const r = await call({ dropoff, weightKg: 1, itemNgn: 25000 });
  assert.ok(r.quotes.length > 0);
  assert.ok(r.quotes.every((q: any) => q.price > 0 && q.providerName && !('quoteToken' in q)));
  assert.equal(r.from.address, pickup.address);
  assert.equal(r.to.state, 'Lagos');
  assert.equal(db.rows('Agreement').length, 0);
  assert.equal(db.rows('Shipment').length, 0);
});

test('a seller without a saved pickup is asked for one, and can price from a typed one without saving it', async () => {
  await assert.rejects(call({ dropoff, weightKg: 1, itemNgn: 25000 }, 'new'), /NO_SAVED_PICKUP/);
  const r = await call({ pickup: { address: '7 Broad Street, Lagos Island', state: 'Lagos' }, dropoff, weightKg: 1, itemNgn: 25000 }, 'new');
  assert.ok(r.quotes.length > 0);
  assert.equal(db.table('User').get('new')!.courierPickup, undefined);
});

test('bad input is refused with a plain message', async () => {
  await assert.rejects(call({ dropoff: { address: 'x', state: 'Lagos' }, weightKg: 1, itemNgn: 25000 }), /INVALID_ADDRESS/);
  await assert.rejects(call({ dropoff, weightKg: 0, itemNgn: 25000 }), /INVALID_PARCEL/);
  await assert.rejects(call({ dropoff, weightKg: 1, itemNgn: 10 }), /INVALID_REQUEST/);
});

test('a seller with a phone from abroad can still check prices: the pickup phone stands in for the buyer', async () => {
  db.seed('User', { id: 'abroad', phoneNumber: '+12025550101', courierPickup: JSON.stringify(pickup) });
  const r = await call({ dropoff, weightKg: 1, itemNgn: 2500 }, 'abroad');
  assert.ok(r.quotes.length > 0);
});
