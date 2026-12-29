import test from 'node:test';
import assert from 'node:assert/strict';
import { otherNames, pruneSimilar } from './search-understanding';
import { handlesFor, searchNearbyStorefronts, shopNameMatch, similarMatch } from './nearby-storefronts';
import { nearbySearch } from './nearby-search';

const q = (text: string) => text.split(' ');

test('a listing that is the same kind of thing is similar, by its hidden search words', () => {
  assert.equal(similarMatch({ title: 'Bone straight 22 inches', searchWords: 'wig human hair' }, q('wig')), 0.4);
  assert.equal(similarMatch({ title: 'Nike Air Force 1', searchWords: 'sneaker canvas shoe trainers' }, q('canvas shoes')), 0.4);
  assert.equal(similarMatch({ title: 'Bone straight 22 inches' }, q('wig')), null, 'nothing says it is a wig');
});

test('another name the search AI gave finds the item', () => {
  assert.equal(similarMatch({ title: 'Human hair bundle' }, q('bone straight'), ['wig', 'human hair']), 0.3);
  assert.equal(similarMatch({ title: 'Rice cooker' }, q('bone straight'), ['wig', 'human hair']), null);
});

test('the thing asked for is the last word: a phone charger is a charger, not a phone', () => {
  assert.equal(similarMatch({ title: 'Samsung Galaxy A15', searchWords: 'phone handset' }, q('phone charger')), null);
  assert.equal(similarMatch({ title: 'Fast adapter 25W', searchWords: 'charger' }, q('phone charger')), 0.4);
});

test('similar never crosses a model number', () => {
  assert.equal(similarMatch({ title: 'iPhone 12 Pro', searchWords: 'phone iphone handset' }, q('iphone 13')), null);
  assert.equal(similarMatch({ title: 'Apple handset 13 Pro Max', searchWords: 'iphone phone' }, q('iphone 13')), 0.4);
});

test('a search can name a shop, with small slips and missing words', () => {
  assert.equal(shopNameMatch('Zainab’s Hair Palace', q('zainab hair')), true);
  assert.equal(shopNameMatch("Zainab's Hair Palace", q('zainabs hair palace')), true);
  assert.equal(shopNameMatch('Zainab’s Hair Palace', q('zara')), false);
  assert.equal(shopNameMatch('Zainab’s Hair Palace', q('zainab phones')), false);
  assert.equal(shopNameMatch('AB Stores', q('ab')), false, 'too short to be a name search');
  assert.deepEqual(handlesFor(q('zainab hair')), ['zainab-hair', 'zainabhair']);
  assert.deepEqual(handlesFor(q('wig')), ['wig']);
});

test('other names are short, letters only, and capped', () => {
  assert.deepEqual(otherNames(['Wig', 'human hair', 'iphone 14', 'a very long name indeed', 'wig', 5, null]), ['wig', 'human hair']);
  assert.equal(otherNames(Array.from({ length: 20 }, (_, i) => `name ${String.fromCharCode(97 + i)}`)).length, 8);
  assert.deepEqual(otherNames('wig'), []);
});

test('pruning keeps everything unless the model answers for every title', async () => {
  assert.deepEqual(await pruneSimilar('wig', ['Bone straight', 'Wig cap'], async () => '{"keep":[true,false]}'), [true, false]);
  assert.equal(await pruneSimilar('wig', ['Bone straight', 'Wig cap'], async () => '{"keep":[true]}'), null);
  assert.equal(await pruneSimilar('wig', ['Bone straight'], async () => { throw new Error('AI_GLOBAL_LIMIT'); }), null);
  assert.equal(await pruneSimilar('wig', [], async () => '{"keep":[]}'), null);
});

// Shops in Ikeja: one names the wig, one sells the same thing under another title, one sells something else,
// and one is a hair shop by name only.
const shops = [
  { id: 'exact', ownerId: 'exact', name: 'Kemi Beauty', handle: 'kemi-beauty', status: 'LIVE', city: 'Ikeja', nearbyLatitude: 6.6, nearbyLongitude: 3.35, logo: { key: 'storefronts/x/logo/1.jpg' } },
  { id: 'near', ownerId: 'near', name: 'Tola Hair', handle: 'tola-hair', status: 'LIVE', city: 'Ikeja', nearbyLatitude: 6.6, nearbyLongitude: 3.35 },
  { id: 'other', ownerId: 'other', name: 'Zainab’s Wig Palace', handle: 'zainab-wigs', status: 'LIVE', city: 'Ikeja' },
  { id: 'far', ownerId: 'far', name: 'Far Gadgets', handle: 'far-gadgets', status: 'LIVE', city: 'Kano' },
];
const listings: Record<string, any[]> = {
  exact: [{ id: 'l1', title: 'Curly wig', active: true, price: 30000 }, { id: 'l1b', title: 'Wig cap', active: true, price: 1500 }],
  near: [{ id: 'l2', title: 'Bone straight 22 inches', active: true, price: 45000, searchWords: 'wig human hair' }],
  other: [{ id: 'l3', title: 'Hair cream', active: true, price: 3000 }],
  far: [{ id: 'l4', title: 'Power bank', active: true, price: 9000 }],
};
const client = { models: {
  Storefront: {
    storefrontsByGeoCell: async () => ({ data: [] }),
    storefrontsByCity: async ({ city }: { city: string }) => ({ data: shops.filter(shop => shop.city === city) }),
    storefrontByHandle: async ({ handle }: { handle: string }) => ({ data: shops.filter(shop => shop.handle === handle) }),
  },
  User: { get: async () => ({ data: { kycTier: 'NIN', completedCount: 4 } }) },
  Listing: { listingsByStorefront: async ({ storefrontId }: { storefrontId: string }) => ({ data: listings[storefrontId] }) },
  Rating: { ratingsByRatee: async () => ({ data: [] }) },
  PayoutDestination: { payoutDestinationsByUser: async ({ userId }: any) => ({ data: [{ userId, accountNumber: '0123456789', bankCode: '058', createdAt: '2026-01-01T00:00:00.000Z' }] }) },
  MainPayout: { get: async () => ({ data: null }) },
} };

test('exact rows sort above similar rows, and each says which it is', async () => {
  const r = await searchNearbyStorefronts(client, { city: 'Ikeja', product: 'wig' });
  assert.deepEqual(r.sellers.map(s => [s.handle, s.product, s.match]), [
    ['kemi-beauty', 'Curly wig', 'exact'],
    ['tola-hair', 'Bone straight 22 inches', 'similar'],
  ]);
  assert.equal(r.sellers[0].logo, 'storefronts/x/logo/1.jpg');
  assert.equal(r.sellers[1].logo, null);
});

test('a search for a shop’s name shows the shop itself, even from another city', async () => {
  const local = await searchNearbyStorefronts(client, { city: 'Ikeja', product: 'Zainab wig palace' });
  assert.deepEqual(local.sellers, []);
  assert.deepEqual(local.shops.map(s => [s.handle, s.name, s.items]), [['zainab-wigs', 'Zainab’s Wig Palace', 1]]);
  const away = await searchNearbyStorefronts(client, { city: 'Ikeja', product: 'far gadgets' });
  assert.deepEqual(away.shops.map(s => s.handle), ['far-gadgets'], 'found by its link');
  assert.deepEqual((await searchNearbyStorefronts(client, { city: 'Ikeja', product: 'power bank' })).sellers, [], 'its items are not offered as nearby');
});

test('a buyer who types an area finds shops around it however the shop wrote its area', async () => {
  const lekki = { id: 'lekki', ownerId: 'lekki', name: 'Lekki Wigs', handle: 'lekki-wigs', status: 'LIVE', city: 'Lekki Phase 1, Lagos', nearbyLatitude: 6.45, nearbyLongitude: 3.47 };
  const cells: string[] = [];
  const byCell = { models: { ...client.models,
    Storefront: { ...client.models.Storefront, storefrontsByCity: async () => ({ data: [] }),
      storefrontsByGeoCell: async ({ geoCell }: { geoCell: string }) => { cells.push(geoCell); return { data: geoCell === '25:13' ? [lekki] : [] }; } },
    Listing: { listingsByStorefront: async () => ({ data: [{ id: 'w', title: 'Curly wig', active: true, price: 30000 }] }) },
  } };
  const r = await searchNearbyStorefronts(byCell, { city: 'Lekki', product: 'wig' });
  assert.deepEqual(r.sellers.map(s => s.handle), ['lekki-wigs']);
  assert.equal(r.sellers[0].distanceKm, null, 'no distance is claimed from a typed area');
  assert.equal(r.radiusKm, null);
  assert.ok(cells.includes('25:13'));
});

test('search still answers when AI is unavailable', async () => {
  const none = async () => ({ externalStatus: 'unneeded', businesses: [] }) as any;
  const r = await nearbySearch(client, { city: 'Ikeja', product: 'wig' }, true, async () => { throw new Error('AI_GLOBAL_LIMIT'); }, none, async () => { throw new Error('AI_GLOBAL_LIMIT'); });
  assert.deepEqual(r.sellers.map(s => s.match), ['exact', 'similar']);
});

test('the search AI adds other names, and one look drops similar items that are not the same kind of thing', async () => {
  let countedForGoogle: string[] = [];
  const external = async (_c: string, _p: string, sellers: any[]) => { countedForGoogle = sellers.map(s => s.handle); return { externalStatus: 'ready', businesses: [] } as any; };
  const withCream = { models: { ...client.models, Listing: { listingsByStorefront: async ({ storefrontId }: { storefrontId: string }) =>
    ({ data: storefrontId === 'other' ? [{ id: 'l3', title: 'Hair cream', active: true, price: 3000, searchWords: 'human hair care' }] : listings[storefrontId] }) } } };
  const kept = await nearbySearch(withCream, { city: 'Ikeja', product: 'bone straight' }, true, async () => '{"product":"bone straight","names":["wig","human hair"]}', external,
    async (_product, titles) => JSON.stringify({ keep: titles.map(title => title !== 'Hair cream') }));
  assert.deepEqual(kept.sellers.map(s => [s.handle, s.match]), [['tola-hair', 'exact'], ['kemi-beauty', 'similar']]);
  assert.deepEqual(countedForGoogle, ['tola-hair'], 'similar items do not count as shops that have it');
  // Signed out: no names and no pruning, only the listing's own search words.
  let asked = 0;
  const signedOut = await nearbySearch(withCream, { city: 'Ikeja', product: 'wig' }, false, async () => { asked++; return '{}'; }, external, async () => { asked++; return '{}'; });
  assert.equal(asked, 0);
  assert.deepEqual(signedOut.sellers.map(s => s.match), ['exact', 'similar']);
});
