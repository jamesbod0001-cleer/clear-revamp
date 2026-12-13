import test from 'node:test';
import assert from 'node:assert/strict';
import { riderMinutesAway, riderNearNotice, riderNearRadiusM } from '../functions/shared/rider-near';
import { RULES } from '../functions/shared/rules';

const home = { lat: 6.5244, lng: 3.3792 };
const north = (m: number) => ({ lat: home.lat + m / 111_195, lng: home.lng });

test('A rider within the near distance after pickup is a few minutes away', () => {
  assert.equal(riderNearRadiusM(), RULES.delivery.riderCitySpeedKmh * 1000 * RULES.delivery.riderNearMinutes / 60);
  assert.equal(riderMinutesAway('OUT_FOR_DELIVERY', home, north(1_500)), 5);
  assert.equal(riderMinutesAway('IN_TRANSIT', home, north(300)), 1);
});

test('No notice before pickup, far away, at the door, or with a poor fix', () => {
  assert.equal(riderMinutesAway('BOOKED', home, north(1_000)), null);
  assert.equal(riderMinutesAway('OUT_FOR_DELIVERY', home, north(riderNearRadiusM() + 200)), null);
  assert.equal(riderMinutesAway('OUT_FOR_DELIVERY', home, north(50)), null);
  assert.equal(riderMinutesAway('OUT_FOR_DELIVERY', home, { ...north(1_000), accuracyM: 900 }), null);
  assert.equal(riderMinutesAway('OUT_FOR_DELIVERY', null, north(1_000)), null);
});

test('The notice reads like the board', () => {
  assert.deepEqual(riderNearNotice(null, 5), { heading: 'Your rider is 5 minutes away', text: 'Have your delivery code ready. Check the item before you share it.' });
  assert.equal(riderNearNotice('Musa', 1).heading, 'Musa is 1 minute away');
});
