import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/storefront-action/handler');
const call = async (action: string, payload: Record<string, unknown>, sub = 'seller') =>
  JSON.parse(await handler({ identity: { sub }, arguments: { action, payload: JSON.stringify(payload) } }) as string);

/** Makes every Storefront write fail the way the table does, for one test. */
function failStorefrontWrites(t: { after: (fn: () => void) => void }) {
  const model = db.model.bind(db);
  db.model = (name: string) => name !== 'Storefront' ? model(name) : new Proxy(model(name), {
    get: (target: any, prop: string) => prop === 'create' || prop === 'update'
      ? async () => ({ data: null, errors: [{ errorType: 'DynamoDB:DynamoDbException' }] }) : target[prop],
  });
  t.after(() => { db.model = model; });
}

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'seller', firstName: 'Tunde', legalFirstName: 'Tunde', kycTier: 'NIN', completedCount: 5, trustScore: 70 });
});

test('a shop made or edited with City left blank is saved without a city', async () => {
  const shop = await call('create', { name: 'Tunde Gadgets', handle: 'tunde-gadgets', city: '  ' });
  assert.equal(shop.handle, 'tunde-gadgets');
  assert.ok(!('city' in db.rows('Storefront')[0]), 'an empty city is never written to the city index');
  await call('update', { name: 'Tunde Gadgets', city: ' Ikeja ' });
  assert.equal(db.rows('Storefront')[0].city, 'Ikeja');
  const saved = await call('update', { name: 'Tunde Phones', city: '' });
  assert.equal(saved.name, 'Tunde Phones');
  assert.equal(db.rows('Storefront')[0].city, null);
});

test('a shop write that fails is reported, not passed off as saved', async (t) => {
  db.seed('Storefront', { id: 'shop', ownerId: 'seller', handle: 'tunde', status: 'LIVE' });
  failStorefrontWrites(t);
  await assert.rejects(call('update', { name: 'New name' }), /SAVE_FAILED\|We could not save your storefront/);
  await assert.rejects(call('setStatus', { status: 'PAUSED' }), /SAVE_FAILED/);
  db.tables.get('Storefront')!.clear();
  await assert.rejects(call('create', { name: 'Tunde Gadgets', handle: 'tunde-gadgets' }), /SAVE_FAILED\|We could not create your storefront/);
});

test('an appointment time that was removed before anyone booked it can be listed again', async () => {
  db.seed('Storefront', { id: 'shop', ownerId: 'seller', handle: 'tunde', status: 'LIVE' });
  const startsAt = new Date(Math.ceil(Date.now() / 60_000) * 60_000 + 86_400_000).toISOString();
  const slot = { title: 'Braiding', category: 'service_work', price: 15000, stock: 1, bookingStartsAt: startsAt };
  const listed = await call('upsertListing', slot);
  await assert.rejects(call('upsertListing', slot), /BOOKING_ALREADY_LISTED/);
  await call('deleteListing', { id: listed.id });
  assert.equal(db.table('Listing').get(listed.id)!.active, false);
  const again = await call('upsertListing', { ...slot, price: 18000 });
  assert.equal(again.id, listed.id);
  assert.deepEqual([db.rows('Listing').length, db.table('Listing').get(listed.id)!.active, db.table('Listing').get(listed.id)!.price], [1, true, 18000]);

  await call('deleteListing', { id: listed.id });
  db.seed('Listing', { ...db.table('Listing').get(listed.id)!, stock: 0, soldCount: 1 });
  await assert.rejects(call('upsertListing', slot), /BOOKING_ALREADY_LISTED/, 'a slot someone booked is never put back on sale');
});

test('a seller chooses how far their items show and whether buyers can collect from the shop', async () => {
  await call('create', { name: 'Tunde Gadgets', handle: 'tunde-gadgets', city: 'Ikeja' });
  await call('update', { reachKm: 5, offerPickup: true });
  assert.deepEqual([db.rows('Storefront')[0].reachKm, db.rows('Storefront')[0].offerPickup], [5, true]);
  await call('update', { reachKm: null });
  assert.equal(db.rows('Storefront')[0].reachKm, null, 'empty means the whole city');
  await assert.rejects(call('update', { reachKm: 7 }), /INVALID_REACH/);
  await assert.rejects(call('update', { offerPickup: 'yes' }), /INVALID_PICKUP/);
  await call('update', { hideSoldOut: true });
  assert.equal(db.rows('Storefront')[0].hideSoldOut, true);
  await assert.rejects(call('update', { hideSoldOut: 1 }), /INVALID_SETTING/);
});
