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
  // A seller on their first day: verified ID and a payout bank, no completed deals, no trust score yet.
  db.seed('User', { id: 'seller', firstName: 'Tunde', legalFirstName: 'Tunde', kycTier: 'NIN' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', userId: 'seller', accountName: 'Tunde Bello', createdAt: '2026-11-01T00:00:00.000Z' });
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

test('a verified seller with a payout bank opens a shop on day one; without ID or a bank the shop stays closed', async () => {
  const eligibility = (sub = 'seller') => handler({ identity: { sub }, fieldName: 'getStorefrontEligibility', arguments: {} }) as Promise<any>;
  assert.deepEqual([(await eligibility()).eligible, (await eligibility()).missing], [true, []]);
  assert.equal((await call('create', { name: 'Tunde Gadgets', handle: 'tunde-gadgets', city: 'Ikeja' })).status, 'LIVE');

  db.seed('User', { id: 'nobank', firstName: 'Ada', kycTier: 'NIN' });
  assert.deepEqual((await eligibility('nobank')).missing, ['Add a payout bank account in your own name']);
  await assert.rejects(call('create', { name: 'Ada Shop', handle: 'ada-shop' }, 'nobank'), /NOT_ELIGIBLE\|Add a payout bank/);

  db.seed('User', { id: 'noid', firstName: 'Bola' });
  db.seed('PayoutDestination', { accountNumber: '1111111111', bankCode: '044', userId: 'noid', accountName: 'Bola A', createdAt: '2026-11-01T00:00:00.000Z' });
  await assert.rejects(call('create', { name: 'Bola Shop', handle: 'bola-shop' }, 'noid'), /NOT_ELIGIBLE\|Verify your NIN/);

  db.seed('User', { id: 'lost', firstName: 'Chi', kycTier: 'NIN', lostDisputes: 1 });
  db.seed('PayoutDestination', { accountNumber: '2222222222', bankCode: '044', userId: 'lost', accountName: 'Chi O', createdAt: '2026-11-01T00:00:00.000Z' });
  await assert.rejects(call('create', { name: 'Chi Shop', handle: 'chi-shop' }, 'lost'), /NOT_ELIGIBLE\|No lost disputes/);
});

test('a new seller’s item and order stay within the new-seller cap, which lifts after three completed deals', async () => {
  await call('create', { name: 'Tunde Gadgets', handle: 'tunde-gadgets', city: 'Ikeja' });
  await assert.rejects(call('upsertListing', { title: 'Standing fan', category: 'physical_goods', price: 60000 }), /NEW_SELLER_LIMIT\|While your shop is new, one item can cost at most ₦50,000/);
  const fan = await call('upsertListing', { title: 'Desk fan', category: 'physical_goods', price: 30000, stock: 5 });
  db.seed('User', { id: 'buyer', firstName: 'Ngozi', kycTier: 'NIN' });
  await assert.rejects(call('buyListing', { listingId: fan.id, quantity: 2 }, 'buyer'), /NEW_SELLER_LIMIT\|This shop is new on Cleer/);
  const one = await call('buyListing', { listingId: fan.id, quantity: 1 }, 'buyer');
  assert.equal(db.table('Agreement').get(one.id)!.status, 'AWAITING_FUNDING');

  db.seed('User', { ...db.table('User').get('seller'), completedCount: 3 });
  assert.equal((await call('upsertListing', { title: 'Standing fan', category: 'physical_goods', price: 60000 })).price, 60000);
  const two = await call('buyListing', { listingId: fan.id, quantity: 2 }, 'buyer');
  assert.equal(db.table('Agreement').get(two.id)!.amount, 60000);
});

test('Edit shop: the name is tidied and changes once in 30 days; the picture must be the seller’s own', async () => {
  db.seed('User', { id: 'seller', firstName: 'Tunde', legalFirstName: 'Tunde', kycTier: 'NIN', identityId: 'eu-west-1:seller' });
  await call('create', { name: 'Tunde Gadgets', handle: 'tunde-gadgets', city: 'Ikeja' });
  // Saving the page with the name as it was is not a name change.
  await call('update', { name: 'Tunde Gadgets', bio: 'Phones and laptops' });
  assert.equal(db.rows('Storefront')[0].nameChangedAt, undefined);
  const renamed = await call('update', { name: '  Tunde  Phones 0803 123 4567 ', instagram: 'https://instagram.com/tunde.phones/' });
  assert.equal(renamed.name, 'Tunde Phones');
  assert.equal(renamed.instagram, 'tunde.phones');
  assert.ok(db.rows('Storefront')[0].nameChangedAt);
  await assert.rejects(call('update', { name: 'Tunde Laptops' }), /NAME_CHANGE_WAIT\|You can change your shop name again on/);
  await assert.rejects(call('update', { name: 'ab' }), /INVALID_NAME/);
  // Other details still save while the name waits.
  assert.equal((await call('update', { name: 'Tunde Phones', hours: 'Mon to Sat' })).hours, 'Mon to Sat');

  const withLogo = await call('update', { logo: { key: 'storefronts/eu-west-1:seller/logo/1.jpg' } });
  assert.deepEqual(withLogo.logo, { key: 'storefronts/eu-west-1:seller/logo/1.jpg' });
  await assert.rejects(call('update', { logo: { key: 'storefronts/eu-west-1:someone-else/logo/1.jpg' } }), /INVALID_MEDIA_KEY/);
  assert.equal((await call('update', { logo: null })).logo, null);
});

test('seller listing checkout can resume the same deal after the seller closes the listing',async()=>{
  await call('create',{name:'Tunde Gadgets',handle:'tunde-gadgets',city:'Ikeja'});
  const fan=await call('upsertListing',{title:'Desk fan',category:'physical_goods',price:30000,stock:5});
  db.seed('User',{id:'buyer',firstName:'Ngozi',kycTier:'NIN'});
  const p={listingId:fan.id,quantity:1,expectedUnitPrice:30000,requestId:'a1234567-1234-1234-1234-123456789012'};
  const a=await call('buyListing',p,'buyer');
  db.table('Listing').get(fan.id)!.active=false;
  const b=await call('buyListing',p,'buyer');
  assert.equal(a.id,b.id);
  assert.equal(db.table('Agreement').size,1);
});
