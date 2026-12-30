import assert from 'node:assert/strict';
import test from 'node:test';
import { nearbyPlaces } from './nearby-places';
import { shopProducts } from './shop-product-lookup';

test('Places only fills the gap below three verified Cleer results', async () => {
  const sellers = Array.from({ length: 3 }, (_, index) => ({ name: `Seller ${index}` }));
  assert.deepEqual(await nearbyPlaces('Lagos', 'phones', sellers, async () => {
    assert.fail('Do not fetch Places credentials for a full list');
  }), { externalStatus: 'unneeded', businesses: [] });
  assert.deepEqual(await nearbyPlaces('Lagos', 'phones', [], undefined),
    { externalStatus: 'disabled', businesses: [] });
});

test('Places returns open Nigerian businesses with call, rating and directions details', async () => {
  const place = (name: string, address: string, businessStatus = 'OPERATIONAL', extra: object = {}) => ({
    id: 'place-id', displayName: { text: name }, formattedAddress: address, businessStatus, ...extra,
  });
  const response = await nearbyPlaces('Yaba', 'phone', [{ name: 'On Cleer' }], async () => 'test-key',
    async (url, options) => {
      assert.equal(url, 'https://places.googleapis.com/v1/places:searchText');
      assert.equal(new Headers(options?.headers).get('x-goog-api-key'), 'test-key');
      const body = JSON.parse(String(options?.body));
      assert.equal(body.regionCode, 'NG');
      // Around a location the place name is left out and Google is held to the square around the buyer.
      assert.equal(body.textQuery, 'phone shops');
      assert.equal(body.locationBias, undefined);
      const { low, high } = body.locationRestriction.rectangle;
      assert.ok(Math.abs(low.latitude - 6.465) < 0.001 && Math.abs(high.latitude - 6.555) < 0.001);
      assert.ok(low.longitude < 3.33 && high.longitude > 3.41);
      return Response.json({ places: [
        place('On Cleer', 'Yaba, Nigeria'),
        place('Closed', 'Yaba, Nigeria', 'CLOSED_PERMANENTLY'),
        place('Elsewhere', 'London, UK'),
        place('Local Shop', 'Yaba, Nigeria', 'OPERATIONAL', {
          rating: 4.3, userRatingCount: 126, currentOpeningHours: { openNow: true },
          internationalPhoneNumber: '+234 802 123 4567', location: { latitude: 6.52, longitude: 3.37 },
        }),
        place('Foreign line', 'Yaba, Nigeria', 'OPERATIONAL', { internationalPhoneNumber: '+44 20 7946 0000', location: { latitude: 6.53, longitude: 3.38 } }),
        place('Corner of the square', 'Yaba, Nigeria', 'OPERATIONAL', { location: { latitude: 6.553, longitude: 3.413 } }),
        place('No position', 'Yaba, Nigeria'),
      ] });
    }, { location: { latitude: 6.51, longitude: 3.37 }, radiusKm: 5 });
  assert.equal(response.externalStatus, 'ready');
  assert.deepEqual(response.businesses.map(item => item.name), ['Local Shop', 'Foreign line']);
  const [local, foreign] = response.businesses;
  assert.equal(new URL(local.mapUrl).pathname, '/maps/dir/');
  assert.equal(new URL(local.mapUrl).searchParams.get('destination_place_id'), 'place-id');
  assert.deepEqual([local.phone, local.rating, local.ratingCount, local.openNow, local.distanceKm],
    ['+2348021234567', 4.3, 126, true, 1.1]);
  assert.deepEqual([foreign.phone, foreign.rating, foreign.openNow, foreign.distanceKm], [null, null, null, 2.5]);
});

test('Places failures leave the Cleer search available', async () => {
  assert.deepEqual(await nearbyPlaces('Lagos', 'phones', [], async () => 'test-key',
    async () => new Response(null, { status: 429 })), { externalStatus: 'unavailable', businesses: [] });
});

test('a refusal from Google is logged with its reason, never the key', async () => {
  const logged: unknown[][] = [];
  const warn = console.warn;
  console.warn = (...args: unknown[]) => { logged.push(args); };
  try {
    const body = { error: { code: 403, status: 'PERMISSION_DENIED', message: 'Permission denied on the service.',
      details: [{ '@type': 'type.googleapis.com/google.rpc.ErrorInfo', reason: 'ACCESS_DENIED', domain: 'googleapis.com' }] } };
    assert.deepEqual(await nearbyPlaces('Lagos', 'phones', [], async () => 'secret-test-key',
      async () => new Response(JSON.stringify(body), { status: 403 })), { externalStatus: 'unavailable', businesses: [] });
    assert.deepEqual(await nearbyPlaces('Lagos', 'phones', [], async () => { throw new Error('no secret'); }),
      { externalStatus: 'unavailable', businesses: [] });
  } finally { console.warn = warn; }
  assert.deepEqual(logged[0], ['NEARBY_PLACES_REFUSED', JSON.stringify({ http: 403, status: 'PERMISSION_DENIED', reason: 'ACCESS_DENIED' })]);
  assert.deepEqual(logged[1], ['NEARBY_PLACES_FAILED', 'Error']);
  assert.ok(!JSON.stringify(logged).includes('secret-test-key') && !JSON.stringify(logged).includes('phones'));
});

test('Places keeps Nigerian addresses that Google writes without a trailing "Nigeria"', async () => {
  const place = (name: string, address: string) => ({
    id: `id-${name}`, displayName: { text: name }, formattedAddress: address, businessStatus: 'OPERATIONAL',
  });
  const response = await nearbyPlaces('Ikeja', 'phone', [], async () => 'test-key', async () => Response.json({ places: [
    place('Computer Village Shop', '8a Otigba St, Ikeja, 101233, Lagos'),
    place('Allen Shop', 'Allen, Lagos 101233, Ogun State'),
    place('Abuja Shop', 'Wuse, Abuja FCT'),
    place('Texas Shop', 'Main St, Austin, TX 73301, USA'),
    place('Lagos Street, Texas', '12 Lagos Rd, Dallas, TX 75201, USA'),
  ] }), {});
  assert.deepEqual(response.businesses.map(item => item.name), ['Computer Village Shop', 'Allen Shop', 'Abuja Shop']);
});

test('Places shows up to ten shops, closest first, and names the area only without a location', async () => {
  const places = Array.from({ length: 14 }, (_, i) => ({
    id: `id-${i}`, displayName: { text: `Shop ${i}` }, formattedAddress: 'Kano, Nigeria', businessStatus: 'OPERATIONAL',
    location: { latitude: 12 + (14 - i) * 0.01, longitude: 8.59 },
  }));
  const near = await nearbyPlaces('Kano', 'rice', [], async () => 'test-key', async () => Response.json({ places }),
    { location: { latitude: 12, longitude: 8.59 }, radiusKm: 100 });
  assert.equal(near.businesses.length, 10);
  assert.deepEqual(near.businesses.slice(0, 2).map(item => item.name), ['Shop 13', 'Shop 12']);
  await nearbyPlaces('Kano', 'rice', [], async () => 'test-key', async (_url, options) => {
    const body = JSON.parse(String(options?.body));
    assert.equal(body.textQuery, 'rice shops in Kano, Nigeria');
    assert.equal(body.locationRestriction, undefined);
    return Response.json({ places: [] });
  }, {});
});

test('Places marks the shops Ava can check online, and their links stay on the server', async () => {
  const place = (n: number, websiteUri?: string) => ({
    id: `ChIJonlineshop${n}`, displayName: { text: `Shop ${n}` }, formattedAddress: 'Yaba, Nigeria', businessStatus: 'OPERATIONAL', websiteUri,
  });
  const response = await nearbyPlaces('Yaba', 'wig', [], async () => 'test-key', async (_url, options) => {
    assert.match(new Headers(options?.headers).get('x-goog-fieldmask') ?? '', /places\.websiteUri/);
    return Response.json({ places: [place(1, 'https://wigsbyada.example/shop'), place(2, 'https://www.instagram.com/wigs_by.ada/'), place(3, 'https://wa.me/2348012345678'), place(4)] });
  }, {});
  assert.deepEqual(response.businesses.map(b => [b.id, b.online]), [['ChIJonlineshop1', true], ['ChIJonlineshop2', true], ['ChIJonlineshop3', false], ['ChIJonlineshop4', false]]);
  // The app gets an id and a yes or no, never an address it could send back for the server to read.
  assert.doesNotMatch(JSON.stringify(response), /wigsbyada|instagram/);
  const looked: string[] = [];
  const out = await shopProducts('u', { product: 'wig', shops: response.businesses.map(b => b.id) }, {
    website: async site => { looked.push(site); return null; },
    instagram: async name => { looked.push(`ig:${name}`); return null; },
    facebook: async () => null,
  }, async () => true);
  assert.deepEqual(looked.sort(), ['https://wigsbyada.example/shop', 'ig:wigs_by.ada']);
  assert.deepEqual(out.checked.sort(), ['ChIJonlineshop1', 'ChIJonlineshop2']);
});
