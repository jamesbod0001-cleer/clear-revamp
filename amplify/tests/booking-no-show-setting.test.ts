import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { RULES } from '../functions/shared/rules';
import { requireBookingNoShowClaim } from '../functions/shared/booking-no-show';
import { deskRows } from '../functions/shared/service-desk';

// Biz-Bookings: each seller sets whether a booked customer who doesn't come can be charged the no-show share. The
// customer agrees to the shop's terms at booking, and the booking keeps them.
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/storefront-action/handler');
const call = async (action: string, payload: Record<string, unknown>, sub: string) => {
  const out = JSON.parse(await handler({ identity: { sub }, arguments: { action, payload: JSON.stringify(payload) } }) as string);
  return action === 'buyListing' && out?.id ? db.table('Agreement').get(out.id) ?? out : out;
};
const shop = () => db.table('Storefront').get('shop')!;
const terms = { acceptBookingNoShowTerms: true, acceptBookingLateCancelTerms: true };

beforeEach(() => {
  db.tables.clear();
  for (const id of ['seller', 'buyer', 'other']) db.seed('User', { id, firstName: id, kycTier: 'NIN', completedCount: 5, trustScore: 70 });
  db.seed('Storefront', { id: 'shop', ownerId: 'seller', handle: 'sunny', name: 'Sunny Cuts', status: 'LIVE' });
  db.seed('PayoutDestination', { userId: 'seller', bankCode: '058', accountNumber: '0123456789' });
});

async function slot() {
  const start = new Date(Date.now() + 3 * 3_600_000);
  start.setUTCSeconds(0, 0);
  const startsAt = start.toISOString();
  const listing = await call('upsertListing', { title: 'Braids', category: 'service_work', price: 8000, stock: 1, bookingStartsAt: startsAt }, 'seller');
  return { listing, startsAt };
}

test('the owner turns the no-show claim off and on; anything but yes or no is refused', async () => {
  await call('update', { bookingNoShowOff: true }, 'seller');
  assert.equal(shop().bookingNoShowOff, true);
  await call('update', { bookingNoShowOff: false }, 'seller');
  assert.equal(shop().bookingNoShowOff, false);
  for (const bad of ['yes', 1, null]) await assert.rejects(call('update', { bookingNoShowOff: bad }, 'seller'), /INVALID_SETTING/);
  assert.equal(shop().bookingNoShowOff, false);
});

test('only the owner can change it: another user has no shop to change, and the shop team may not', async () => {
  await assert.rejects(call('update', { bookingNoShowOff: true }, 'other'), /NOT_FOUND/);
  db.seed('StoreStaff', { id: 'staff', storefrontId: 'shop', ownerId: 'seller', staffUserId: 'other', role: 'LISTINGS', status: 'ACTIVE' });
  await assert.rejects(call('update', { bookingNoShowOff: true, asStoreId: 'shop' }, 'other'), /FORBIDDEN/);
  assert.equal(shop().bookingNoShowOff, undefined);
});

test('with the claim on, a booking carries the rule’s share and wait, and keeps them if the seller turns it off', async () => {
  const { listing, startsAt } = await slot();
  const order = await call('buyListing', { listingId: listing.id, expectedBookingStartsAt: startsAt, ...terms }, 'buyer');
  assert.equal(order.bookingNoShowPercent, RULES.orders.bookingNoShowPercent);
  assert.equal(order.bookingLateCancelAccepted, true);
  assert.match(order.description, new RegExp(`from ${RULES.orders.bookingNoShowWaitMs / 60_000} minutes after the start time`));
  await call('update', { bookingNoShowOff: true }, 'seller');
  const start = Date.parse(startsAt);
  assert.throws(() => requireBookingNoShowClaim(order, 'seller', start + RULES.orders.bookingNoShowWaitMs - 1), /BOOKING_TOO_EARLY/);
  assert.doesNotThrow(() => requireBookingNoShowClaim(order, 'seller', start + RULES.orders.bookingNoShowWaitMs));
  const [row] = deskRows([{ ...order, status: 'IN_PROGRESS' }], 'seller', start - 1, start + 1, new Map());
  assert.equal(row.noShowMinutes, RULES.orders.bookingNoShowWaitMs / 60_000);
});

test('a shop with the claim off takes bookings with no no-show or late-cancel terms, even if the app agreed to them', async () => {
  await call('update', { bookingNoShowOff: true }, 'seller');
  const { listing, startsAt } = await slot();
  const order = await call('buyListing', { listingId: listing.id, expectedBookingStartsAt: startsAt, ...terms }, 'buyer');
  assert.equal(order.bookingNoShowPercent ?? null, null);
  assert.ok(!order.bookingLateCancelAccepted);
  assert.doesNotMatch(order.description, /miss the appointment/);
  assert.throws(() => requireBookingNoShowClaim(order, 'seller', Date.parse(startsAt) + 3 * 3_600_000), /NO_SHOW_NOT_AVAILABLE/);
  const [row] = deskRows([{ ...order, status: 'IN_PROGRESS' }], 'seller', 0, Date.parse(startsAt) + 1, new Map());
  assert.equal(row.noShowMinutes, null);
});
