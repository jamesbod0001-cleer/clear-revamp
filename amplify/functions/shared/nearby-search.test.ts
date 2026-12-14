import assert from 'node:assert/strict';
import test from 'node:test';
import { nearbySearch as rawSearch } from './nearby-search';

// Every seller in these searches has a payout bank unless a test says otherwise (noBank lists owners without one).
const noBank = new Set<string>();
const withBank = (client: any) => ({ models: {
  PayoutDestination: { list: async ({ filter }: any) => ({ data: noBank.has(filter.userId.eq) ? [] : [{ userId: filter.userId.eq, accountNumber: '0123456789', bankCode: '058', createdAt: '2026-01-01T00:00:00.000Z' }] }) },
  MainPayout: { get: async () => ({ data: null }) },
  ...client.models } });
const nearbySearch: typeof rawSearch = (client: any, ...rest: any[]) => (rawSearch as any)(withBank(client), ...rest);

const client = { models: {
  Storefront: { storefrontsByGeoCell: async () => ({ data: [] }), storefrontsByCity: async () => ({ data: [
    { id: 'shop', ownerId: 'owner', name: 'Phone store', handle: 'phone-store', status: 'LIVE' },
  ] }) },
  User: { get: async () => ({ data: { kycTier: 'NIN' } }) },
  Listing: { listingsByStorefront: async () => ({ data: [{ title: 'iPhone 13', active: true }] }) },
} };

test('AI interprets the request and a Cleer vendor prevents Google lookup', async () => {
  const result = await nearbySearch(client, { city: 'Lagos', product: 'Abeg I want iPhone 13' }, true,
    async () => '{"product":"iPhone 13"}', async (_city, _product, sellers) => {
      assert.equal(sellers[0].name, 'Phone store');
      return { externalStatus: 'unneeded', businesses: [] };
    });
  assert.equal(result.sellers[0].name, 'Phone store');
  assert.equal(result.externalStatus, 'unneeded');
  // What the buyer sees and sends to shops: the product in their own casing, without the filler.
  assert.equal(result.understood, 'iPhone 13');
});

test('Google is queried server-side after no vendor matches and AI cannot change the product model', async () => {
  const result = await nearbySearch(client, { city: 'Lagos', product: 'I dey find iPhone 14', latitude: 6.5125, longitude: 3.3721, radiusKm: 25 }, true,
    async () => '{"product":"iPhone 13"}', async (city, product, sellers, options) => {
      assert.deepEqual([city, product, sellers], ['Lagos', 'iphone 14', []]);
      assert.deepEqual(options, { location: { latitude: 6.51, longitude: 3.37 }, radiusKm: 25 });
      return { externalStatus: 'ready', businesses: [{ name: 'Outside shop', address: 'Lagos, Nigeria', mapUrl: 'https://www.google.com/maps/dir/',
        id: 'ChIJtestplace01', online: false, phone: null, rating: null, ratingCount: null, openNow: null, distanceKm: null }] };
    });
  assert.equal(result.businesses[0].name, 'Outside shop');
  assert.equal(result.radiusKm, 25);
  assert.ok(!('location' in result));
});

test('a Cleer vendor still triggers Google until three sellers have the item', async () => {
  const result = await nearbySearch(client, { city: 'Lagos', product: 'iPhone 13' }, false,
    async () => assert.fail('No AI for short searches'), async (_city, _product, sellers) => {
      assert.equal(sellers.length, 1);
      return { externalStatus: 'ready', businesses: [] };
    });
  assert.equal(result.externalStatus, 'ready');
});

test('when AI cannot respond, regular Cleer search remains available', async () => {
  const result = await nearbySearch(client, { city: 'Lagos', product: 'I dey find iPhone 13' }, true,
    async () => { throw Error('AI unavailable'); });
  assert.equal(result.sellers.length, 1);
});
