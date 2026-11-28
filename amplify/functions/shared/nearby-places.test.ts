import assert from 'node:assert/strict';
import test from 'node:test';
import { nearbyPlaces } from './nearby-places';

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
      assert.deepEqual(body.locationBias, { circle: { center: { latitude: 6.51, longitude: 3.37 }, radius: 5000 } });
      return Response.json({ places: [
        place('On Cleer', 'Yaba, Nigeria'),
        place('Closed', 'Yaba, Nigeria', 'CLOSED_PERMANENTLY'),
        place('Elsewhere', 'London, UK'),
        place('Local Shop', 'Yaba, Nigeria', 'OPERATIONAL', {
          rating: 4.3, userRatingCount: 126, currentOpeningHours: { openNow: true },
          internationalPhoneNumber: '+234 802 123 4567', location: { latitude: 6.52, longitude: 3.37 },
        }),
        place('Foreign line', 'Yaba, Nigeria', 'OPERATIONAL', { internationalPhoneNumber: '+44 20 7946 0000' }),
      ] });
    }, { location: { latitude: 6.51, longitude: 3.37 }, radiusKm: 5 });
  assert.equal(response.externalStatus, 'ready');
  assert.deepEqual(response.businesses.map(item => item.name), ['Local Shop', 'Foreign line']);
  const [local, foreign] = response.businesses;
  assert.equal(new URL(local.mapUrl).pathname, '/maps/dir/');
  assert.equal(new URL(local.mapUrl).searchParams.get('destination_place_id'), 'place-id');
  assert.deepEqual([local.phone, local.rating, local.ratingCount, local.openNow, local.distanceKm],
    ['+2348021234567', 4.3, 126, true, 1.1]);
  assert.deepEqual([foreign.phone, foreign.rating, foreign.openNow, foreign.distanceKm], [null, null, null, null]);
});

test('Places failures leave the Cleer search available', async () => {
  assert.deepEqual(await nearbyPlaces('Lagos', 'phones', [], async () => 'test-key',
    async () => new Response(null, { status: 429 })), { externalStatus: 'unavailable', businesses: [] });
});
