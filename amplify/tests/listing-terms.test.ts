// Run: npx tsx --test amplify/tests/listing-terms.test.ts
// Nearby and Nearby-Service: a shop's own rider fee, a service's call-out fee, parts included, and quote-only jobs.
import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { listingTerms } from '../functions/shared/listing-terms';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler: shop } = await import('../functions/storefront-action/handler');
const store = async (action: string, payload: any, sub = 'buyer') => JSON.parse(await shop({ identity: { sub }, arguments: { action, payload: JSON.stringify(payload) } } as any) as string);

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', firstName: 'Tunde', kycTier: 'NIN', accountStatus: 'ACTIVE', lifetimeVolume: 0, reservedVolume: 0, completedCount: 5, trustScore: 70 });
  for (const [n, id] of ['halima', 'chidi', 'kunle'].entries()) {
    db.seed('User', { id, firstName: id, kycTier: 'NIN', accountStatus: 'ACTIVE', lifetimeVolume: 0, reservedVolume: 0, completedCount: 14, trustScore: 91, phoneNumber: '+2348030000000', isPhoneVerified: true });
    db.seed('PayoutDestination', { accountNumber: `012345678${n}`, bankCode: '044', userId: id, accountName: id, createdAt: '2026-11-01T00:00:00Z' });
    db.seed('Storefront', { id: `shop-${id}`, ownerId: id, status: 'LIVE', handle: id });
  }
  // Halima Foods: rice, ₦82,000, her own rider today for ₦2,500.
  db.seed('Listing', { id: 'rice', storefrontId: 'shop-halima', ownerId: 'halima', title: '50kg bag of rice, long grain', price: 82000, category: 'physical_goods', active: true,
    deliveryMethods: ['RIDER', 'COURIER'], ownDeliveryFee: 2500, ownDeliveryDays: 0 });
  // Chidi Plumbing: a fixed ₦18,000 with parts, no call-out. Kunle Works: priced after a look, from ₦15,000.
  db.seed('Listing', { id: 'sink', storefrontId: 'shop-chidi', ownerId: 'chidi', title: 'Kitchen sink leak repair', price: 18000, category: 'service_work', active: true,
    callOutFee: 0, partsIncluded: true, priceKind: 'FIXED' });
  db.seed('Listing', { id: 'tap', storefrontId: 'shop-chidi', ownerId: 'chidi', title: 'Tap replacement', price: 9000, category: 'service_work', active: true, callOutFee: 1500, priceKind: 'FIXED' });
  db.seed('Listing', { id: 'plumbing', storefrontId: 'shop-kunle', ownerId: 'kunle', title: 'General plumbing', price: 15000, category: 'service_work', active: true, priceKind: 'QUOTE' });
});

test('the seller’s terms are checked when a listing is saved', () => {
  assert.deepEqual(listingTerms({ ownDeliveryFee: 2500, ownDeliveryDays: 0 }, 'physical_goods', ['RIDER']), { ownDeliveryFee: 2500, ownDeliveryDays: 0 });
  assert.throws(() => listingTerms({ ownDeliveryFee: 2500, ownDeliveryDays: 0 }, 'physical_goods', ['COURIER']), /INVALID_DELIVERY_FEE/, 'only with the shop’s own rider');
  assert.throws(() => listingTerms({ ownDeliveryFee: 9000, ownDeliveryDays: 0 }, 'physical_goods', ['RIDER']), /INVALID_DELIVERY_FEE/, 'at most ₦5,000');
  assert.throws(() => listingTerms({ ownDeliveryFee: 2500, ownDeliveryDays: 9 }, 'physical_goods', ['RIDER']), /INVALID_DELIVERY_DAYS/);
  assert.throws(() => listingTerms({ ownDeliveryFee: 1000, ownDeliveryDays: 0 }, 'service_work', ['RIDER']), /INVALID_DELIVERY_FEE/);
  assert.deepEqual(listingTerms({ callOutFee: 1500, partsIncluded: false, priceKind: 'QUOTE' }, 'service_work', []), { callOutFee: 1500, partsIncluded: false, priceKind: 'QUOTE' });
  assert.throws(() => listingTerms({ callOutFee: 1500 }, 'physical_goods', []), /INVALID_CALL_OUT/);
  assert.throws(() => listingTerms({ priceKind: 'CHEAP' }, 'service_work', []), /INVALID_LISTING/);
  assert.deepEqual(listingTerms({ title: 'x' }, 'physical_goods', ['RIDER']), {}, 'a form that does not send them leaves them as they were');
});

test('the shop’s own rider: the fee is paid with the item, held, and the seller’s only once it is delivered', async () => {
  const { id } = await store('buyListing', { listingId: 'rice', ownRider: true, expectedOwnDeliveryFee: 2500, expectedUnitPrice: 82000 });
  const a = db.table('Agreement').get(id)!;
  assert.equal(a.amount, 84500, 'item plus delivery');
  assert.equal(a.deliveryFee, 2500);
  assert.equal(a.deliveryFeeState, 'SELLER_SHIPS');
  assert.equal(a.deliveryChoice, 'SELF');
  assert.equal(JSON.parse(a.deliveryQuote).etaDays, 0);
});

test('without the rider, nothing is added; a changed fee stops checkout', async () => {
  const { id } = await store('buyListing', { listingId: 'rice', expectedUnitPrice: 82000 });
  assert.equal(db.table('Agreement').get(id)!.amount, 82000);
  assert.equal(db.table('Agreement').get(id)!.deliveryFee ?? null, null);
  await assert.rejects(store('buyListing', { listingId: 'rice', ownRider: true, expectedOwnDeliveryFee: 2000 }), /LISTING_CHANGED/);
  db.seed('Listing', { ...db.table('Listing').get('rice')!, deliveryMethods: ['COURIER'] });
  await assert.rejects(store('buyListing', { listingId: 'rice', ownRider: true }), /INVALID_DELIVERY/);
});

test('a service’s call-out fee is paid with the job and named on the deal', async () => {
  const { id } = await store('buyListing', { listingId: 'tap', expectedCallOutFee: 1500, expectedUnitPrice: 9000 });
  const a = db.table('Agreement').get(id)!;
  assert.equal(a.amount, 10500);
  assert.match(a.description, /includes ₦1,500 call-out/);
  const { id: sink } = await store('buyListing', { listingId: 'sink', expectedCallOutFee: 0 });
  assert.equal(db.table('Agreement').get(sink)!.amount, 18000, 'no call-out, nothing added');
  await assert.rejects(store('buyListing', { listingId: 'tap', expectedCallOutFee: 0 }), /LISTING_CHANGED/);
});

test('a job priced after a look is never bought at its estimate', async () => {
  await assert.rejects(store('buyListing', { listingId: 'plumbing' }), /QUOTE_ONLY/);
  assert.equal(db.rows('Agreement').length, 0);
});
