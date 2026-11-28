import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { deliverByFor } from '../functions/shared/cancel';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/storefront-action/handler');
const dayOffset = (days: number) => new Date(Date.now() + 3_600_000 + days * 86_400_000).toISOString().slice(0, 10);
const call = async (action: string, payload: Record<string, unknown>, sub: string) => {
  const response = await handler({ identity: { sub }, arguments: { action, payload: JSON.stringify(payload) } });
  assert.equal(typeof response, 'string');
  const out = JSON.parse(response as string);
  // buyListing answers with the id only; read back what was stored.
  return action === 'buyListing' && out?.id ? db.table('Agreement').get(out.id) ?? out : out;
};

beforeEach(() => {
  db.tables.clear();
  for (const id of ['seller', 'buyer']) db.seed('User', { id, firstName: id, kycTier: 'NIN', completedCount: 5, trustScore: 70 });
  db.seed('Storefront', { id: 'shop', ownerId: 'seller', status: 'LIVE' });
  db.seed('PayoutDestination', { userId: 'seller', bankCode: '058', accountNumber: '0123456789' });
});

test('a preorder fixes the published delivery date and purchase quantity on the agreement', async () => {
  const date = dayOffset(1);
  const listing = await call('upsertListing', {
    title: 'Ankara fabric', category: 'physical_goods', price: 2500, stock: 5, preOrderDeliveryDate: date,
  }, 'seller');
  await assert.rejects(call('buyListing', { listingId: listing.id }, 'buyer'), /LISTING_CHANGED/);
  const order = await call('buyListing', {
    listingId: listing.id, expectedPreOrderDate: date, quantity: 2,
  }, 'buyer');
  assert.equal(order.amount, 5000);
  assert.equal(order.storefrontQuantity, 2);
  assert.equal(order.expectedReleaseDate, date);
  assert.equal(order.payBy, new Date(`${date}T00:00:00+01:00`).toISOString());
  assert.equal(deliverByFor(order), new Date(`${date}T23:59:59+01:00`).toISOString());
  assert.equal(db.rows('Listing')[0].stock, 5, 'opening checkout does not consume stock');
  const edit = { id: listing.id, title: listing.title, price: listing.price, category: listing.category };
  const changedDate = dayOffset(14);
  await call('upsertListing', { ...edit, preOrderDeliveryDate: changedDate, expectedPreOrderDate: date }, 'seller');
  assert.equal(db.rows('Agreement')[0].expectedReleaseDate, date);
  await assert.rejects(call('buyListing', {
    listingId: listing.id, expectedPreOrderDate: date,
  }, 'buyer'), /LISTING_CHANGED/);
  await assert.rejects(call('upsertListing', {
    ...edit, preOrderDeliveryDate: dayOffset(21), expectedPreOrderDate: date,
  }, 'seller'), /LISTING_CHANGED/);
});

test('invalid dates, untracked quantities and closed batches cannot be used for preorders', async () => {
  const listing = { title: 'Ankara fabric', category: 'physical_goods', price: 2500, stock: 2 };
  for (const date of ['2099-02-30', dayOffset(0), dayOffset(-1)]) {
    await assert.rejects(call('upsertListing', { ...listing, preOrderDeliveryDate: date }, 'seller'), /INVALID_PREORDER_DATE/);
  }
  await assert.rejects(call('upsertListing', {
    ...listing, stock: null, preOrderDeliveryDate: dayOffset(7),
  }, 'seller'), /INVALID_PREORDER/);
  db.seed('Listing', { ...listing, id: 'closed', active: true, ownerId: 'seller', storefrontId: 'shop', preOrderDeliveryDate: dayOffset(-1) });
  await assert.rejects(call('buyListing', { listingId: 'closed' }, 'buyer'), /PREORDER_CLOSED/);
});

test('a paid service slot has one place and a fixed Nigeria appointment time', async () => {
  const start = new Date(Date.now() + 3_600_000);
  start.setUTCSeconds(0, 0);
  const startsAt = start.toISOString();
  const payload = { title: 'Hair appointment', category: 'service_work', price: 7500, stock: 1, bookingStartsAt: startsAt };

  const listing = await call('upsertListing', payload, 'seller');
  await assert.rejects(call('upsertListing', { ...payload, title: 'Other service' }, 'seller'), /BOOKING_ALREADY_LISTED/);
  await assert.rejects(call('upsertListing', { ...payload, id: listing.id, bookingStartsAt: '2099-01-02T10:00:00.000Z' }, 'seller'), /BOOKING_TIME_LOCKED/);
  await assert.rejects(call('buyListing', { listingId: listing.id, expectedBookingStartsAt: startsAt, quantity: 2 }, 'buyer'), /BOOKING_CLOSED/);

  const order = await call('buyListing', { listingId: listing.id, expectedBookingStartsAt: startsAt }, 'buyer');
  assert.equal(order.bookingStartsAt, startsAt);
  assert.equal(order.payBy, startsAt);
  assert.equal(order.storefrontQuantity, 1);
  assert.equal(deliverByFor(order), startsAt);
  assert.match(order.description, /Hair appointment.*WAT/);
});

test('timed price drops preserve the quoted price and cannot be restarted early', async () => {
  const create = { title: 'Ankara fabric', category: 'physical_goods', price: 2500, stock: 5 };
  const row = await call('upsertListing', create, 'seller');
  await assert.rejects(call('startPriceDrop', { id: row.id, percent: 10, hours: 24 }, 'buyer'), /NOT_FOUND/);
  await call('startPriceDrop', { id: row.id, percent: 10, hours: 24 }, 'seller');
  await assert.rejects(call('upsertListing', { ...create, id: row.id, price: 3000, expectedPrice: 2500 }, 'seller'), /PRICE_DROP_ACTIVE/);
  await assert.rejects(call('buyListing', { listingId: row.id, expectedUnitPrice: 2500 }, 'buyer'), /LISTING_CHANGED/);
  const order = await call('buyListing', { listingId: row.id, expectedUnitPrice: 2250, quantity: 2 }, 'buyer');
  assert.equal(order.amount, 4500);
  assert.equal(Date.parse(order.payBy) - Date.parse(order.createdAt), 30 * 60_000);
  await call('endPriceDrop', { id: row.id }, 'seller');
  assert.equal(db.rows('Agreement')[0].amount, 4500);
  await assert.rejects(call('buyListing', { listingId: row.id, expectedUnitPrice: 2250 }, 'buyer'), /LISTING_CHANGED/);
  await assert.rejects(call('startPriceDrop', { id: row.id, percent: 10, hours: 24 }, 'seller'), /PRICE_DROP_TOO_SOON/);
});

test('a recently increased regular price cannot be used as the basis for an offer', async () => {
  const create = { title: 'Ankara fabric', category: 'physical_goods', price: 2500, stock: 5 };
  const row = await call('upsertListing', create, 'seller');
  await call('upsertListing', { ...create, id: row.id, price: 3000, expectedPrice: 2500 }, 'seller');
  await assert.rejects(call('startPriceDrop', { id: row.id, percent: 10, hours: 24 }, 'seller'), /PRICE_RECENTLY_RAISED/);
});
