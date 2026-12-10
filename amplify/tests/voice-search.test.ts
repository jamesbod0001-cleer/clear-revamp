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

test('Ava understands a clear request in one turn and searches without asking', async () => {
  const { avaTurn } = await import('../functions/shared/voice-search');
  let sent: any;
  const model = async (input: string) => { sent = JSON.parse(input); return JSON.stringify({ product: 'iPhone 13', city: 'Lekki', details: { condition: 'tokunbo', colour: 'black' }, reply: null, chips: [] }); };
  const r = await avaTurn('u', 'abeg I dey find black iPhone 13 tokunbo for Lekki', {}, model, allow);
  assert.equal(r.product, 'iPhone 13');
  assert.equal(r.city, 'Lekki');
  assert.deepEqual(r.details, { colour: 'black', condition: 'tokunbo' });
  assert.equal(r.reply, null, 'nothing is missing, so Ava does not ask');
  assert.equal(sent.followUpsLeft, 1);
  assert.deepEqual(sent.turns, [{ buyer: 'abeg I dey find black iPhone 13 tokunbo for Lekki' }]);
});

test('Ava asks one natural follow-up, in her own words, only when needed', async () => {
  const { avaTurn } = await import('../functions/shared/voice-search');
  const ask = async () => JSON.stringify({ product: 'phone', city: null, details: {}, reply: 'Okay o, which phone you dey look for, and which area?', chips: ['iPhone', 'Samsung'] });
  const first = await avaTurn('u', 'I need phone', { areaKnown: false }, ask, allow);
  assert.equal(first.reply, 'Okay o, which phone you dey look for, and which area?');
  assert.deepEqual(first.chips, ['iPhone', 'Samsung']);
  assert.deepEqual(first.asked, [first.reply]);

  let sent: any;
  const answer = async (input: string) => { sent = JSON.parse(input); return JSON.stringify({ product: 'Samsung A15', city: 'Ikeja', details: {}, reply: 'Which colour?', chips: [] }); };
  const second = await avaTurn('u', 'Samsung A15 for Ikeja', { ...first, areaKnown: false }, answer, allow);
  assert.deepEqual(sent.turns, [{ buyer: 'I need phone' }, { ava: first.reply }, { buyer: 'Samsung A15 for Ikeja' }], 'the model sees the whole short chat');
  assert.equal(sent.followUpsLeft, 0);
  assert.equal(second.product, 'Samsung A15');
  assert.equal(second.city, 'Ikeja');
  assert.equal(second.reply, null, 'never a second follow-up, whatever the model says');
});

test('Ava never says or keeps anything the buyer did not say, or a line that fails a check', async () => {
  const { avaTurn, avaLine, AVA } = await import('../functions/shared/voice-search');
  const invented = async () => JSON.stringify({ product: 'Apple iPhone 13 Pro Max', city: 'Victoria Island', details: { colour: 'gold', size: '128gb' }, reply: null });
  const r = await avaTurn('u', 'iPhone 13 128gb for Ikeja', { areaKnown: true }, invented, allow);
  assert.deepEqual([r.product, r.city, r.details], ['iPhone 13 128gb', 'Ikeja', { size: '128gb' }]);
  assert.equal(avaLine('Call 08035551234 to confirm?'), null);
  assert.equal(avaLine('Visit https://x.co?'), null);
  assert.equal(avaLine('Okay, which size?'), 'Okay, which size?');
  assert.equal(avaLine('I will search now.'), null, 'a follow-up is a question');
  const bad = async () => JSON.stringify({ product: 'wig', city: null, details: {}, reply: 'Send your BVN to continue?' });
  assert.equal((await avaTurn('u', 'I need wig', { areaKnown: false }, bad, allow)).reply, AVA.askArea, 'a bad line is replaced by the plain area question');
  assert.equal((await avaTurn('u', 'I need wig', { areaKnown: true }, async () => JSON.stringify({ product: 'wig', reply: '' }), allow)).reply, null);
});

test('signed out, busy or broken, Ava searches at once and asks only for a missing area', async () => {
  const { avaTurn, AVA } = await import('../functions/shared/voice-search');
  let called = false;
  const model = async () => { called = true; return '{}'; };
  assert.deepEqual(await avaTurn(null, 'I dey find generator for Ikeja', {}, model, allow), { product: 'generator', city: 'Ikeja', details: {}, reply: null, chips: [], said: ['I dey find generator for Ikeja'], asked: [] });
  assert.equal(called, false, 'no model for signed-out visitors');
  const r = await avaTurn('u', 'I need wig', { areaKnown: false }, async () => 'nope', allow);
  assert.equal(r.reply, AVA.askArea);
  const place = await avaTurn(null, 'I dey for Lekki', { ...r, areaKnown: false }, model, allow);
  assert.deepEqual([place.product, place.city, place.reply], ['wig', 'Lekki', null], 'the answer to the area question is read as a place');
  assert.equal((await avaTurn('u', 'I need wig', { areaKnown: false }, model, async () => false)).reply, AVA.askArea, 'over the limit: the plain rule');
  await avaTurn('u', 'iPhone call me 08035551234', { areaKnown: true }, model, allow);
  assert.equal(called, false, 'speech with a phone number never reaches the model');
  await assert.rejects(avaTurn('u', '', {}, model, allow), /INVALID_TEXT/);
});
