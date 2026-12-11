import test from 'node:test';
import assert from 'node:assert/strict';
import { publicFirstName, publicName } from './public-name';

test('others see first name and last initial, never the surname', () => {
  assert.equal(publicName({ firstName: 'Chinedu', lastName: 'Eze' }), 'Chinedu E.');
  assert.equal(publicName({ firstName: 'Ngozi', lastName: '' }), 'Ngozi');
  assert.equal(publicName({ firstName: 'Pending', lastName: 'Verification' }), null);
  assert.equal(publicName(null), null);
});

test('the sign-up placeholder is never shown as a first name', () => {
  assert.equal(publicFirstName({ firstName: 'Ngozi' }), 'Ngozi');
  assert.equal(publicFirstName({ firstName: 'Pending' }), null);
  assert.equal(publicFirstName(null), null);
});
