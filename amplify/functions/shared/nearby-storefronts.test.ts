import assert from 'node:assert/strict';
import test from 'node:test';
import { approximateNearbyLocation, listingMatch, searchNearbyStorefronts as rawSearch } from './nearby-storefronts';

// Every seller in these searches has a payout bank unless a test says otherwise (noBank lists owners without one).
const noBank = new Set<string>();
const withBank = (client: any) => ({ models: {
  PayoutDestination: { list: async ({ filter }: any) => ({ data: noBank.has(filter.userId.eq) ? [] : [{ userId: filter.userId.eq, accountNumber: '0123456789', bankCode: '058', createdAt: '2026-01-01T00:00:00.000Z' }] }) },
  MainPayout: { get: async () => ({ data: null }) },
  ...client.models } });
const searchNearbyStorefronts: typeof rawSearch = (client: any, ...rest: any[]) => (rawSearch as any)(withBank(client), ...rest);

test('Nearby returns ranked storefronts and strips private seller fields', async () => {
  const shops = ['personal', 'business', 'hidden', 'frozen', 'flagged', 'sold-out'].map(id =>
    ({ id, ownerId: id, name: id, handle: id, status: 'LIVE', city: 'Lagos', whatsapp: 'private' }));
  const client = { models: {
    Storefront: { storefrontsByGeoCell: async () => ({ data: [] }), storefrontsByCity: async ({ city }: { city: string }) => ({ data: city === 'Lagos' ? shops : [] }) },
    User: { get: async ({ id }: { id: string }) => ({ data: {
      kycTier: id === 'business' ? 'BUSINESS' : 'NIN',
      accountStatus: id === 'frozen' ? 'FROZEN' : 'ACTIVE',
      lostDisputes: id === 'flagged' ? 1 : 0,
      privacyStorefrontSearch: id !== 'hidden',
      phoneNumber: 'private',
    } }) },
    Listing: { listingsByStorefront: async ({ storefrontId }: { storefrontId: string }) =>
      ({ data: [{
        active: true, stock: storefrontId === 'sold-out' ? 0 : 1, title: 'iPhone 13 128GB',
        price: 200000, priceDropAmount: 175000,
        priceDropEndsAt: storefrontId === 'business' ? '2099-01-01T00:00:00Z' : '2000-01-01T00:00:00Z',
      }] }) },
  } };
  const result = await searchNearbyStorefronts(client, { city: 'lagos', product: 'I dey find iPhone 13' });
  assert.equal(result.searchTerm, 'iphone 13');
  assert.deepEqual(result.sellers.map(seller => seller.handle), ['business', 'personal']);
  assert.deepEqual(result.sellers.map(({ price, salePrice, stock }) => [price, salePrice, stock]), [
    [200000, 175000, 1], [200000, null, 1],
  ]);
  assert.ok(!JSON.stringify(result).includes('private'));
  await assert.rejects(searchNearbyStorefronts(client, { city: 'lagos', product: '' }), /INVALID_SEARCH/);
});


test('distance breaks trust ties and does not expose coordinates', async () => {
  assert.deepEqual(approximateNearbyLocation(6.5125, 3.3721), { latitude: 6.51, longitude: 3.37 });
  assert.equal(approximateNearbyLocation(200, 3.37), null);
  const result = await searchNearbyStorefronts({ models: {
    Storefront: { storefrontsByGeoCell: async () => ({ data: [] }), storefrontsByCity: async () => ({ data: [
      { id: 'farther', ownerId: 'far', name: 'Far shop', handle: 'far-shop', status: 'LIVE', nearbyLatitude: 6.6, nearbyLongitude: 3.37 },
      { id: 'nearer', ownerId: 'near', name: 'Near shop', handle: 'near-shop', status: 'LIVE', nearbyLatitude: 6.52, nearbyLongitude: 3.37 },
    ] }) },
    User: { get: async () => ({ data: { kycTier: 'NIN', trustScore: 60 } }) },
    Listing: { listingsByStorefront: async () => ({ data: [{ active: true, title: 'Phone' }] }) },
  } }, { city: 'Lagos', product: 'phone', latitude: 6.51, longitude: 3.37 });
  assert.deepEqual(result.sellers.map(seller => [seller.handle, seller.distanceKm]), [['near-shop', 1], ['far-shop', 10]]);
  assert.ok(!JSON.stringify(result).includes('Latitude'));
  assert.ok(!JSON.stringify(result).includes('latitude'));
});

test('a radius hides shops that shared an area beyond it and keeps shops without one', async () => {
  const client = { models: {
    Storefront: { storefrontsByGeoCell: async () => ({ data: [] }), storefrontsByCity: async () => ({ data: [
      { id: 'farther', ownerId: 'far', name: 'Far shop', handle: 'far-shop', status: 'LIVE', nearbyLatitude: 6.6, nearbyLongitude: 3.37 },
      { id: 'nearer', ownerId: 'near', name: 'Near shop', handle: 'near-shop', status: 'LIVE', nearbyLatitude: 6.52, nearbyLongitude: 3.37 },
      { id: 'unknown', ownerId: 'unknown', name: 'City shop', handle: 'city-shop', status: 'LIVE' },
    ] }) },
    User: { get: async () => ({ data: { kycTier: 'NIN', trustScore: 60 } }) },
    Listing: { listingsByStorefront: async () => ({ data: [{ id: 'listing-1', active: true, title: 'Phone' }] }) },
  } };
  const within = await searchNearbyStorefronts(client, { city: 'Lagos', product: 'phone', latitude: 6.51, longitude: 3.37, radiusKm: 5 });
  assert.deepEqual(within.sellers.map(seller => seller.handle).sort(), ['city-shop', 'near-shop']);
  assert.equal(within.radiusKm, 5);
  assert.equal(within.sellers[0].listingId, 'listing-1');
  // An unknown radius, or a radius without a location, is ignored rather than refused.
  const noLocation = await searchNearbyStorefronts(client, { city: 'Lagos', product: 'phone', radiusKm: 5 });
  assert.equal(noLocation.sellers.length, 3);
  assert.equal(noLocation.radiusKm, null);
  const odd = await searchNearbyStorefronts(client, { city: 'Lagos', product: 'phone', latitude: 6.51, longitude: 3.37, radiusKm: 7 });
  assert.equal(odd.sellers.length, 3);
});


test('a shop that shows its items only within 5 km is left out for a buyer farther away', async () => {
  const client = { models: {
    Storefront: { storefrontsByGeoCell: async () => ({ data: [] }), storefrontsByCity: async () => ({ data: [
      { id: 'farther', ownerId: 'far', name: 'Far shop', handle: 'far-shop', status: 'LIVE', nearbyLatitude: 6.6, nearbyLongitude: 3.37, reachKm: 5 },
      { id: 'wide', ownerId: 'wide', name: 'Wide shop', handle: 'wide-shop', status: 'LIVE', nearbyLatitude: 6.6, nearbyLongitude: 3.37 },
    ] }) },
    User: { get: async () => ({ data: { kycTier: 'NIN', trustScore: 60 } }) },
    Listing: { listingsByStorefront: async () => ({ data: [{ active: true, title: 'Phone' }] }) },
  } };
  const r = await searchNearbyStorefronts(client, { city: 'Lagos', product: 'phone', latitude: 6.51, longitude: 3.37 });
  assert.deepEqual(r.sellers.map(seller => seller.handle), ['wide-shop']);
  const near = await searchNearbyStorefronts(client, { city: 'Lagos', product: 'phone', latitude: 6.58, longitude: 3.37 });
  assert.deepEqual(near.sellers.map(seller => seller.handle).sort(), ['far-shop', 'wide-shop']);
});

test('Nearby follows a listing page and distinguishes similar model numbers', async () => {
  const client = { models: {
    Storefront: { storefrontsByGeoCell: async () => ({ data: [] }), storefrontsByCity: async () => ({ data: [
      { id: 'shop', ownerId: 'owner', name: 'Phone shop', handle: 'phone-shop', status: 'LIVE', city: 'Lagos' },
    ] }) },
    User: { get: async () => ({ data: { kycTier: 'NIN', trustScore: 60 } }) },
    Listing: { listingsByStorefront: async (_key: unknown, options: { nextToken?: string }) =>
      options.nextToken ? { data: [
        { active: true, title: 'UK used iPhone 13' },
        { active: true, title: 'iPhone13' },
      ] } : { data: [{ active: true, title: 'iPhone 130' }], nextToken: 'next-page' },
    },
  } };
  const result = await searchNearbyStorefronts(client, { city: 'Lagos', product: 'iPhone 13' });
  assert.deepEqual(result.sellers.map(seller => seller.product), ['iPhone13']);
  const missing = await searchNearbyStorefronts(client, { city: 'Lagos', product: 'iPhone 129' });
  assert.equal(missing.sellers.length, 0);
});

test('a shared location alone finds shops in the map cells around the buyer, with their rating', async () => {
  const { geoCellOf, geoCellsAround } = await import('./nearby-storefronts');
  const shopCell = geoCellOf(6.6, 3.35);
  assert.ok(geoCellsAround(6.52, 3.37).includes(shopCell), 'a shop a few km away is in a neighbouring cell at most');
  const asked: string[] = [];
  const client = { models: {
    Storefront: {
      storefrontsByCity: async () => ({ data: [] }),
      storefrontsByGeoCell: async ({ geoCell }: { geoCell: string }) => { asked.push(geoCell);
        return { data: geoCell === shopCell ? [{ id: 's', ownerId: 'o', name: 'Kemi Phones', handle: 'kemi', status: 'LIVE', city: 'Ikeja', nearbyLatitude: 6.6, nearbyLongitude: 3.35 }] : [] }; },
    },
    User: { get: async () => ({ data: { kycTier: 'NIN', accountStatus: 'ACTIVE', lostDisputes: 0 } }) },
    Listing: { listingsByStorefront: async () => ({ data: [{ id: 'l', active: true, stock: 2, title: 'iPhone 13', price: 450000 }] }) },
    Rating: { ratingsByRatee: async () => ({ data: [{ stars: 5 }, { stars: 4 }] }) },
  } };
  const r = await searchNearbyStorefronts(client, { product: 'iphone 13', latitude: 6.52, longitude: 3.37, radiusKm: 25 });
  assert.equal(r.sellers.length, 1);
  assert.equal(r.sellers[0].rating, 4.5);
  assert.equal(asked.length, new Set(asked).size);
  // Ibadan is about 90 km from this buyer: outside 50 km, inside 100 km, and the wider search reads the cells that far out.
  const far = { models: { ...client.models, Storefront: { storefrontsByCity: async () => ({ data: [] }),
    storefrontsByGeoCell: async ({ geoCell }: { geoCell: string }) => ({ data: geoCell === geoCellOf(7.38, 3.95)
      ? [{ id: 'i', ownerId: 'o', name: 'Ibadan Phones', handle: 'ibadan', status: 'LIVE', city: 'Ibadan', nearbyLatitude: 7.38, nearbyLongitude: 3.95 }] : [] }) } } };
  const at = { product: 'iphone 13', latitude: 6.7, longitude: 3.5 };
  assert.equal((await searchNearbyStorefronts(far, { ...at, radiusKm: 25 })).sellers.length, 0);
  assert.equal((await searchNearbyStorefronts(far, { ...at, radiusKm: 50 })).sellers.length, 0);
  const wide = await searchNearbyStorefronts(far, { ...at, radiusKm: 100 });
  assert.deepEqual([wide.radiusKm, wide.sellers.map(seller => seller.handle)], [100, ['ibadan']]);
  assert.equal(geoCellsAround(6.6, 3.35, 50).length, 25);
  await assert.rejects(searchNearbyStorefronts(client, { product: 'iphone 13' }), /INVALID_SEARCH/, 'no city and no location');
});

test('a buyer in an area also finds shops that only gave the surrounding city, however it was typed', async () => {
  const asked: string[] = [];
  const shops: Record<string, any[]> = {
    Lagos: [{ id: 'city', ownerId: 'city', name: 'City shop', handle: 'city-shop', status: 'LIVE', city: 'Lagos' }],
    IKEJA: [{ id: 'caps', ownerId: 'caps', name: 'Caps shop', handle: 'caps-shop', status: 'LIVE', city: 'IKEJA' }],
    Abuja: [{ id: 'fct', ownerId: 'fct', name: 'Abuja shop', handle: 'abuja-shop', status: 'LIVE', city: 'Abuja' }],
  };
  const client = { models: {
    Storefront: { storefrontsByGeoCell: async () => ({ data: [] }),
      storefrontsByCity: async ({ city }: { city: string }) => { asked.push(city); return { data: shops[city] ?? [] }; } },
    User: { get: async () => ({ data: { kycTier: 'NIN', trustScore: 60 } }) },
    Listing: { listingsByStorefront: async () => ({ data: [{ id: 'listing-1', active: true, title: 'Phone' }] }) },
  } };
  const lagos = await searchNearbyStorefronts(client, { city: 'Ikeja', state: 'Lagos', product: 'phone' });
  assert.deepEqual(lagos.sellers.map(seller => seller.handle).sort(), ['caps-shop', 'city-shop']);
  assert.equal(lagos.city, 'Ikeja');
  const abuja = await searchNearbyStorefronts(client, { city: 'Wuse', state: 'FCT Abuja', product: 'phone' });
  assert.deepEqual(abuja.sellers.map(seller => seller.handle), ['abuja-shop']);
  asked.length = 0;
  await searchNearbyStorefronts(client, { city: 'Lagos', state: 'Lagos', product: 'phone' });
  assert.deepEqual(asked.sort(), ['LAGOS', 'Lagos', 'lagos']);
});

test('Find Product / Service: a service search only matches service listings and shows how each result is had', async () => {
  const shops = [
    { id: 'plumber', ownerId: 'plumber', name: 'Chidi Plumbing', handle: 'chidi-plumbing', status: 'LIVE', city: 'Lagos', offerPickup: false, courierReady: false },
    { id: 'shop', ownerId: 'shop', name: 'Sink Shop', handle: 'sink-shop', status: 'LIVE', city: 'Lagos', offerPickup: true, courierReady: true },
  ];
  const listings: Record<string, any[]> = {
    plumber: [{ id: 'l1', active: true, title: 'Kitchen sink repair', price: 18000, category: 'service_work', bookingStartsAt: '2099-01-01T09:00:00Z' }],
    shop: [{ id: 'l2', active: true, title: 'Kitchen sink', price: 40000, category: 'physical_goods', deliveryMethods: ['RIDER', 'COURIER', 'FAX'] }],
  };
  const client = { models: {
    Storefront: { storefrontsByGeoCell: async () => ({ data: [] }), storefrontsByCity: async () => ({ data: shops }) },
    User: { get: async () => ({ data: { kycTier: 'NIN', trustScore: 60 } }) },
    Listing: { listingsByStorefront: async ({ storefrontId }: { storefrontId: string }) => ({ data: listings[storefrontId] }) },
  } };
  const service = await searchNearbyStorefronts(client, { city: 'Lagos', product: 'sink', kind: 'service' });
  assert.deepEqual(service.sellers.map(s => s.handle), ['chidi-plumbing']);
  assert.equal(service.sellers[0].category, 'service_work');
  assert.equal(service.sellers[0].startsAt, '2099-01-01T09:00:00Z');
  const product = await searchNearbyStorefronts(client, { city: 'Lagos', product: 'sink', kind: 'product' });
  assert.deepEqual(product.sellers.map(s => s.handle), ['sink-shop']);
  assert.deepEqual(product.sellers[0].delivery, ['COURIER', 'RIDER']);
  assert.equal(product.sellers[0].pickup, true);
  assert.equal(product.sellers[0].courierReady, true);
  assert.equal(product.sellers[0].startsAt, null);
  // An older app sends no kind and gets both.
  const both = await searchNearbyStorefronts(client, { city: 'Lagos', product: 'sink' });
  assert.equal(both.sellers.length, 2);
});

test('a result is an exact match, or a close one when only the size or count differs', async () => {
  const { listingMatch } = await import('./nearby-storefronts');
  const asked = (text: string) => text.toLowerCase().replace(/(\p{L})(\p{N})/gu, '$1 $2').replace(/(\p{N})(\p{L})/gu, '$1 $2').replace(/[^\p{L}\p{N}]+/gu, ' ').trim().split(' ');
  const rice = asked('Rice, 50kg bag');
  // The buyer said "bag"; a seller who wrote the size without it still has the exact thing.
  assert.equal(listingMatch('50kg bag of rice, long grain', rice)?.match, 'exact');
  assert.equal(listingMatch('Rice, 50kg (long grain)', rice)?.match, 'exact');
  assert.equal(listingMatch('Rice, 50kg (Mama Gold)', rice)?.match, 'exact');
  // The same thing packed differently.
  assert.equal(listingMatch('Rice, 25kg × 2 bags', rice)?.match, 'close');
  assert.equal(listingMatch('Rice 10kg', rice)?.match, 'close');
  // Something else altogether, or rice with no size given.
  assert.equal(listingMatch('Beans, 50kg bag', rice), null);
  assert.equal(listingMatch('Rice (ask for sizes)', rice), null);
  // A model number is not a size: another model is another phone, but another storage size is close.
  assert.equal(listingMatch('iPhone 12', asked('iPhone 13')), null);
  assert.equal(listingMatch('iPhone 13 256GB', asked('iPhone 13 128GB'))?.match, 'close');
  assert.equal(listingMatch('iPhone 12 128GB', asked('iPhone 13 128GB')), null);
  // "bag" is the thing itself when no size is given.
  assert.equal(listingMatch('Leather shoes', asked('Leather bag')), null);
  assert.equal(listingMatch('Brown leather bag', asked('Leather bag'))?.match, 'exact');
});

test('exact matches come before close ones, and each result says which it is', async () => {
  const shops = [
    { id: 'close', ownerId: 'trusted', name: 'Musa Grains', handle: 'musa-grains', status: 'LIVE', city: 'Ikeja' },
    { id: 'exact', ownerId: 'newer', name: 'Halima Foods', handle: 'halima-foods', status: 'LIVE', city: 'Ikeja' },
  ];
  const client = { models: {
    Storefront: { storefrontsByGeoCell: async () => ({ data: [] }), storefrontsByCity: async () => ({ data: shops }) },
    // The shop with only a close match is the more trusted one: an exact match still goes first.
    User: { get: async ({ id }: { id: string }) => ({ data: { kycTier: 'NIN', trustScore: id === 'trusted' ? 95 : 60 } }) },
    Rating: { ratingsByRatee: async () => ({ data: [] }) },
    Listing: { listingsByStorefront: async ({ storefrontId }: { storefrontId: string }) => ({ data: storefrontId === 'close'
      ? [{ id: 'l1', active: true, title: 'Rice, 25kg × 2 bags', price: 81500 }]
      : [{ id: 'l2', active: true, title: 'Rice, 25kg', price: 41000 }, { id: 'l3', active: true, title: '50kg bag of rice, long grain', price: 82000 }] }) },
  } };
  const result = await searchNearbyStorefronts(client, { city: 'Ikeja', product: 'Rice, 50kg bag' });
  assert.deepEqual(result.sellers.map(seller => [seller.handle, seller.product, seller.match]), [
    ['halima-foods', '50kg bag of rice, long grain', 'exact'],
    ['musa-grains', 'Rice, 25kg × 2 bags', 'close'],
  ]);
});

test('a shop with no payout bank is not shown, and a seller with few completed deals is marked new', async () => {
  const shops = ['paid', 'unpaid', 'seasoned'].map(id => ({ id, ownerId: id, name: id, handle: id, status: 'LIVE', city: 'Lagos' }));
  const client = { models: {
    Storefront: { storefrontsByGeoCell: async () => ({ data: [] }), storefrontsByCity: async ({ city }: { city: string }) => ({ data: city === 'Lagos' ? shops : [] }) },
    User: { get: async ({ id }: { id: string }) => ({ data: { kycTier: 'NIN', accountStatus: 'ACTIVE', lostDisputes: 0, completedCount: id === 'seasoned' ? 3 : 0 } }) },
    Listing: { listingsByStorefront: async () => ({ data: [{ id: 'l', active: true, title: 'Ankara fabric', price: 12000 }] }) },
    Rating: { ratingsByRatee: async () => ({ data: [] }) },
  } };
  noBank.add('unpaid');
  try {
    const found = await searchNearbyStorefronts(client as any, { city: 'Lagos', product: 'ankara fabric' } as any);
    const sellers = (found as any).sellers as any[];
    assert.deepEqual(sellers.map(s => s.handle).sort(), ['paid', 'seasoned']);
    assert.equal(sellers.find(s => s.handle === 'paid').newSeller, true);
    assert.equal(sellers.find(s => s.handle === 'seasoned').newSeller, false);
  } finally { noBank.clear(); }
});

const q = (text: string) => text.toLowerCase().replace(/([a-z])(\d)/g, '$1 $2').replace(/(\d)([a-z])/g, '$1 $2').split(/\s+/);

test('a plural, another name for the thing, or one wrong letter still finds the item', () => {
  assert.equal(listingMatch('Bone straight wig 22 inches', q('bone straight wigs 22 inches'))?.match, 'exact');
  assert.equal(listingMatch('Samsung Galaxy A54 phone', q('samsung handset'))?.match, 'exact');
  assert.equal(listingMatch('Samsung 43 inch television', q('samsumg tv'))?.match, 'exact');
  assert.equal(listingMatch('Sumec Firman generator 3 kva', q('3kva gen'))?.match, 'exact');
  // A word-for-word title still ranks above a looser one.
  assert.ok(listingMatch('Ankara fabric', q('ankara fabric'))!.relevance > listingMatch('Ankara fabrics, 6 yards', q('ankara fabric'))!.relevance);
});

test('loosening never swaps one thing for another', () => {
  assert.equal(listingMatch('Blue skirt', q('blue shirt')), null, 'a short word one letter off is another word');
  assert.equal(listingMatch('iPhone 12', q('iphone 13')), null, 'a model number must be written');
  assert.equal(listingMatch('iPhone 130 case', q('iphone 13')), null);
  assert.equal(listingMatch('Hair dryer', q('wig')), null);
  assert.equal(listingMatch('Leather belt', q('leather bag')), null);
});

test('what the title leaves out can come from the description, shelf or tag, but the thing is named in the title', () => {
  assert.equal(listingMatch('Samsung Galaxy A54', q('samsung phone'), 'Clean UK used phone with charger')?.match, 'exact');
  assert.equal(listingMatch('iPhone 13', q('uk used iphone 13'), 'UK used')?.match, 'exact');
  assert.equal(listingMatch('Galaxy A54', q('iphone 13'), 'Better than an iPhone 13'), null, 'a description alone never makes a match');
  assert.equal(listingMatch('iPhone 12', q('iphone 13'), 'Also have iPhone 13'), null, 'the model must be in the title');
  assert.ok(listingMatch('Samsung Galaxy A54 phone', q('samsung phone'))!.relevance > listingMatch('Samsung Galaxy A54', q('samsung phone'), 'phone')!.relevance);
});

test('among exact matches the nearest comes first, then the lowest price; one list that fails does not stop the search', async () => {
  const shops = [
    { id: 'far', ownerId: 'far', name: 'far', handle: 'far', status: 'LIVE', city: 'Lagos', nearbyLatitude: 6.60, nearbyLongitude: 3.50 },
    { id: 'near-dear', ownerId: 'near-dear', name: 'near-dear', handle: 'near-dear', status: 'LIVE', city: 'Lagos', nearbyLatitude: 6.60, nearbyLongitude: 3.36 },
    { id: 'near-cheap', ownerId: 'near-cheap', name: 'near-cheap', handle: 'near-cheap', status: 'LIVE', city: 'Lagos', nearbyLatitude: 6.60, nearbyLongitude: 3.36 },
  ];
  const price: Record<string, number> = { far: 1000, 'near-dear': 9000, 'near-cheap': 7000 };
  const client = { models: {
    Storefront: {
      storefrontsByGeoCell: async () => ({ data: null, errors: [{ message: 'throttled' }] }),
      storefrontsByCity: async ({ city }: { city: string }) => ({ data: city === 'Lagos' ? shops : [] }),
    },
    // The far shop has the longest history: it no longer outranks a nearer exact match.
    User: { get: async ({ id }: { id: string }) => ({ data: { kycTier: 'NIN', accountStatus: 'ACTIVE', lostDisputes: 0, trustScore: id === 'far' ? 95 : 50, completedCount: id === 'far' ? 80 : 4 } }) },
    Listing: { listingsByStorefront: async ({ storefrontId }: { storefrontId: string }) => ({ data: [{ id: storefrontId, active: true, title: 'Desk fan', price: price[storefrontId] }] }) },
    Rating: { ratingsByRatee: async () => ({ data: [] }) },
  } };
  const found: any = await searchNearbyStorefronts(client as any, { city: 'Lagos', product: 'desk fans', latitude: 6.60, longitude: 3.35 } as any);
  assert.deepEqual(found.sellers.map((s: any) => s.handle), ['near-cheap', 'near-dear', 'far']);
});

test('a shop is found among many paused shops in the same city', async () => {
  const paused = Array.from({ length: 60 }, (_, i) => ({ id: `p${i}`, ownerId: `p${i}`, name: 'x', handle: `paused-${i}`, status: 'PAUSED', city: 'Lagos' }));
  const live = { id: 'live', ownerId: 'live', name: 'live', handle: 'live-shop', status: 'LIVE', city: 'Lagos' };
  const rows = [...paused, live];
  const client = { models: {
    Storefront: { storefrontsByGeoCell: async () => ({ data: [] }),
      storefrontsByCity: async ({ city }: { city: string }, { limit, nextToken }: { limit: number; nextToken?: string }) => {
        if (city !== 'Lagos') return { data: [] };
        const from = Number(nextToken ?? 0);
        return { data: rows.slice(from, from + limit), nextToken: from + limit < rows.length ? String(from + limit) : null };
      } },
    User: { get: async () => ({ data: { kycTier: 'NIN', accountStatus: 'ACTIVE', lostDisputes: 0 } }) },
    Listing: { listingsByStorefront: async () => ({ data: [{ id: 'l', active: true, title: 'Desk fan', price: 5000 }] }) },
    Rating: { ratingsByRatee: async () => ({ data: [] }) },
  } };
  const found: any = await searchNearbyStorefronts(client as any, { city: 'Lagos', product: 'desk fan' } as any);
  assert.deepEqual(found.sellers.map((s: any) => s.handle), ['live-shop']);
});
