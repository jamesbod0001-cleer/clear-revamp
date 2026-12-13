import test from 'node:test';
import assert from 'node:assert/strict';
import { normalisePostcode, postcodeProblem, postcodeMessage } from './abroad-address';
import { courierPlaceAbroad } from './courier-quote';

test('a US ZIP has five digits and starts as its state does', () => {
  assert.equal(postcodeProblem('US', '30309', 'Georgia'), null);
  assert.equal(postcodeProblem('US', '3030', 'Georgia'), 'FORMAT');
  assert.equal(postcodeProblem('US', '10001', 'Georgia'), 'WRONG_REGION');
  assert.equal(postcodeProblem('US', '00501', 'New York'), null, 'New York has a few ZIPs starting 0');
  assert.equal(postcodeProblem('US', '88510', 'Texas'), null, 'El Paso starts 8');
  assert.equal(postcodeMessage('US', 'WRONG_REGION'), 'That ZIP code is not in the state you chose.');
});

test('a Canadian postal code gets its space and must start with its province’s letter', () => {
  assert.equal(normalisePostcode('CA', 'm5j0b8'), 'M5J 0B8');
  assert.equal(postcodeProblem('CA', 'm5j0b8', 'Ontario'), null);
  assert.equal(postcodeProblem('CA', 'M5J 0B8', 'Quebec'), 'WRONG_REGION');
  assert.equal(postcodeProblem('CA', 'D5J 0B8', 'Ontario'), 'FORMAT', 'no postal code starts with D');
});

test('German PLZ and UK postcodes are checked; other countries only for sensible characters', () => {
  assert.equal(postcodeProblem('DE', '10435'), null);
  assert.equal(postcodeProblem('DE', '1043'), 'FORMAT');
  assert.equal(postcodeProblem('GB', 'SW1A 2AA'), null);
  assert.equal(postcodeProblem('GB', '12345'), 'FORMAT');
  assert.equal(postcodeProblem('FR', '75001'), null);
  assert.equal(postcodeProblem('FR', ''), 'MISSING');
});

test('an address abroad is refused with a ZIP from another state, and kept with its region', () => {
  const base = { name: 'Tunde Adeyemi', address: '1250 Peachtree St NE, Apt 4B', city: 'Atlanta', country: 'US', state: 'Georgia', phone: '+14045550142' };
  const ok = courierPlaceAbroad({ ...base, postcode: '30309' });
  assert.equal(ok.state, 'Georgia');
  assert.throws(() => courierPlaceAbroad({ ...base, postcode: '10001' }), /not in the state/);
  const ca = courierPlaceAbroad({ ...base, country: 'CA', state: 'Ontario', city: 'Toronto', postcode: 'm5j0b8', phone: '+14165550142' });
  assert.equal(ca.postcode, 'M5J 0B8');
});
