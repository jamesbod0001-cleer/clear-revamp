import test from 'node:test';
import assert from 'node:assert/strict';
import { areaAfterCityChange, placeIn, placeKeys, shopArea } from './shop-area';
import { cityVariants, geoCellOf } from './nearby-storefronts';

test('create with a listed area sets the map cell', () => {
  assert.deepEqual(shopArea({ city: 'Ikeja', latitude: 6.6018, longitude: 3.3515 }),
    { city: 'Ikeja', nearbyLatitude: 6.6, nearbyLongitude: 3.35, geoCell: geoCellOf(6.6, 3.35) });
});

test('a typed area with no shared point is placed at the centre of the area it names', () => {
  assert.deepEqual(shopArea({ city: ' Ikeja ' }), { city: 'Ikeja', nearbyLatitude: 6.6, nearbyLongitude: 3.35, geoCell: geoCellOf(6.6, 3.35) });
  assert.equal(shopArea({ city: 'Lekki Phase 1, Lagos' }).geoCell, geoCellOf(6.45, 3.47));
  assert.deepEqual(shopArea({ city: 'Somewhere unknown' }), { city: 'Somewhere unknown', nearbyLatitude: null, nearbyLongitude: null, geoCell: null });
  assert.deepEqual(shopArea({ city: '  ' }), { city: null, nearbyLatitude: null, nearbyLongitude: null, geoCell: null });
});

test('the area a seller wrote is found inside longer text; the area wins over its state', () => {
  assert.equal(placeIn('Lekki Phase 1, Lagos')?.name, 'Lekki');
  assert.equal(placeIn('computer village ikeja')?.name, 'Ikeja');
  assert.equal(placeIn('Lagos Island')?.name, 'Lagos Island');
  assert.equal(placeIn('Shop 4, Wuse 2, Abuja')?.name, 'Wuse');
  assert.equal(placeIn('Lagos')?.name, 'Lagos');
  assert.equal(placeIn('Lagoon view'), null, 'a known name must be a whole word');
  assert.equal(placeIn(null), null);
});

test('a typed place is looked up whole and by each part', () => {
  assert.deepEqual(placeKeys('Lekki Phase 1, Lagos'), ['lekki phase 1 lagos', 'lekki phase 1', 'lagos']);
  const variants = cityVariants('Lekki Phase 1, Lagos');
  for (const expected of ['Lekki Phase 1, Lagos', 'Lagos', 'lagos', 'LAGOS', 'Lekki Phase 1', 'lekki phase 1']) assert.ok(variants.includes(expected), expected);
  assert.deepEqual(cityVariants('Ikeja'), ['Ikeja', 'ikeja', 'IKEJA']);
  assert.deepEqual(cityVariants('  '), []);
});

test('a new city moves a point that came from the old city, and leaves a point the seller shared', () => {
  const ikeja = shopArea({ city: 'Ikeja' });
  assert.deepEqual(areaAfterCityChange({ ...ikeja }, 'Yaba'), { nearbyLatitude: 6.51, nearbyLongitude: 3.37, geoCell: geoCellOf(6.51, 3.37) });
  assert.deepEqual(areaAfterCityChange({ city: 'Ikeja', nearbyLatitude: 6.62, nearbyLongitude: 3.33 }, 'Yaba'), {}, 'shared from the phone: kept');
  assert.deepEqual(areaAfterCityChange({ city: null }, 'Yaba'), { nearbyLatitude: 6.51, nearbyLongitude: 3.37, geoCell: geoCellOf(6.51, 3.37) });
  assert.deepEqual(areaAfterCityChange({ ...ikeja }, 'Somewhere unknown'), { nearbyLatitude: null, nearbyLongitude: null, geoCell: null });
  assert.deepEqual(areaAfterCityChange({ city: null }, null), {});
});
