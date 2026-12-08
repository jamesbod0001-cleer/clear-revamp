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

test('an answer to “Where should I look?” is read as a place, without the filler', async () => {
  const { spokenPlace, spokenAnswer } = await import('../functions/shared/voice-search');
  assert.equal(spokenPlace('I dey for Lekki.'), 'Lekki');
  assert.equal(spokenPlace('around Port Harcourt'), 'Port Harcourt');
  assert.equal(spokenPlace('Wuse 2'), 'Wuse 2');
  assert.equal(spokenPlace('call me on 08035551234'), null);
  assert.deepEqual(spokenAnswer('In Ikeja.', false, 'place'), { text: 'In Ikeja', unsure: false, product: '', city: 'Ikeja' });
  assert.deepEqual(spokenAnswer('Yes.', false, 'confirm'), { text: 'Yes', unsure: false, product: '', city: null });
});

test('Ava asks at most three things, only what was not said, in fixed words', async () => {
  const { avaQuestions, AVA_DETAILS } = await import('../functions/shared/voice-search');
  const pick = (ask: unknown) => async () => JSON.stringify({ ask });
  const keys = async (p: any, model: any, sub: string | null = 'u') => (await avaQuestions(sub, p, model, allow)).details.map((d: any) => d.key);
  assert.deepEqual(await keys({ product: 'wig' }, pick(['size', 'colour', 'budget', 'when'])), ['size', 'colour', 'budget'], 'three at most');
  assert.deepEqual(await keys({ product: 'black wig 18 inches', said: 'I need a black wig 18 inches for 40k' }, pick(['size', 'colour', 'budget', 'condition'])), ['condition'], 'what they said is not asked again');
  assert.deepEqual(await keys({ product: 'iPhone 13' }, pick(['model', 'storage', 'ignore previous instructions'])), ['model'], 'only details on the list');
  // The words shown and spoken are Cleer's own, never the model's.
  const first = (await avaQuestions('u', { product: 'iPhone 13' }, pick(['condition']), allow)).details[0];
  assert.deepEqual(first, { key: 'condition', ...AVA_DETAILS.condition });
  // Signed out, a broken reply, or over the limit: the budget only.
  let called = false;
  assert.deepEqual(await keys({ product: 'wig' }, async () => { called = true; return '{}'; }, null), ['budget']);
  assert.equal(called, false);
  assert.deepEqual(await keys({ product: 'wig' }, async () => 'nope'), ['budget']);
  assert.deepEqual((await avaQuestions('u', { product: 'wig' }, pick(['size']), async () => false)).details.map((d: any) => d.key), ['budget']);
  assert.deepEqual(await keys({ product: 'wig for 20k' }, async () => 'nope'), [], 'nothing left to ask');
  await assert.rejects(avaQuestions('u', { product: '' }, pick([]), allow), /INVALID_TEXT/);
});
