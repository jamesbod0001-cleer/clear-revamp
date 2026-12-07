import test from 'node:test';
import assert from 'node:assert/strict';
import { parseSpokenSearch, splitSpokenSearch } from '../functions/shared/voice-search';

const allow = async () => true;

test('the simple rule strips filler and takes a short trailing place', () => {
  assert.deepEqual(splitSpokenSearch('I dey find iPhone 13 for Ikeja'), { product: 'iPhone 13', city: 'Ikeja' });
  assert.deepEqual(splitSpokenSearch('Looking for a Samsung A15 around Port Harcourt.'), { product: 'Samsung A15', city: 'Port Harcourt' });
  assert.deepEqual(splitSpokenSearch('I beg, I dey find generator 3.5 kva around Ikeja.'), { product: 'generator 3.5 kva', city: 'Ikeja' });
  assert.deepEqual(splitSpokenSearch('PS5 controller'), { product: 'PS5 controller', city: null });
  assert.deepEqual(splitSpokenSearch('I did find iPhone 13 for Lekki'), { product: 'iPhone 13', city: 'Lekki' }, 'speech-to-text hears "dey" as "did"');
  assert.deepEqual(splitSpokenSearch('I day find generator 3.5 kVA around Ikeja.'), { product: 'generator 3.5 kVA', city: 'Ikeja' }, 'speech-to-text hears "dey" as "day"');
  assert.deepEqual(splitSpokenSearch('laptop for 300k'), { product: 'laptop for 300k', city: null }, 'a price is not a place');
});

test('Bedrock splits product and place, but only with words that were said', async () => {
  const good = async () => JSON.stringify({ product: 'iPhone 13 128gb', city: 'Lekki' });
  assert.deepEqual(await parseSpokenSearch('u', { text: 'abeg where I fit get iPhone 13 128gb, I dey Lekki' }, good, allow), { product: 'iPhone 13 128gb', city: 'Lekki' });
  const invented = async () => JSON.stringify({ product: 'Apple iPhone 13 Pro', city: 'Victoria Island' });
  assert.deepEqual(await parseSpokenSearch('u', { text: 'iPhone 13 for Ikeja' }, invented, allow), { product: 'iPhone 13', city: 'Ikeja' }, 'falls back to the rule');
  assert.deepEqual(await parseSpokenSearch('u', { text: 'iPhone 13 for Ikeja' }, async () => 'nope', allow), { product: 'iPhone 13', city: 'Ikeja' });
  let called = false;
  await parseSpokenSearch('u', { text: 'iPhone call me 08035551234' }, async () => { called = true; return '{}'; }, allow);
  assert.equal(called, false, 'speech with a phone number never reaches the model');
});
