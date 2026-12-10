import test from 'node:test';
import assert from 'node:assert/strict';
import { publicName } from './public-name';

test('others see first name and last initial, never the surname', () => {
  assert.equal(publicName({ firstName: 'Chinedu', lastName: 'Eze' }), 'Chinedu E.');
  assert.equal(publicName({ firstName: 'Ngozi', lastName: '' }), 'Ngozi');
  assert.equal(publicName({ firstName: 'Pending', lastName: 'Verification' }), null);
  assert.equal(publicName(null), null);
});
