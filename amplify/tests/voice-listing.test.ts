import test from 'node:test';
import assert from 'node:assert/strict';
import { draftListingFromVoice, amountsSaid, sanitizeDraft } from '../functions/shared/voice-listing';

const allow = async () => true;
const said = 'iPhone 13 128 gig UK used, na 450k, I get two for hand, battery health 89 percent';

test('the model’s draft is kept only where it matches what the seller said', async () => {
  const model = async () => JSON.stringify({ title: 'iPhone 13 128 gig', price: 450000, stock: 2, tag: 'UK used', description: 'battery health 89 percent', category: 'physical_goods' });
  assert.deepEqual(await draftListingFromVoice('seller', { text: said }, model, allow),
    { title: 'iPhone 13 128 gig', price: 450000, stock: 2, tag: 'UK used', description: 'battery health 89 percent', category: 'physical_goods' });
});

test('invented prices, quantities and words are dropped', () => {
  const d = sanitizeDraft({ title: 'Apple iPhone 13 Pro', price: 500000, stock: 5, tag: 'Like new', description: 'Comes with warranty' }, said);
  assert.deepEqual([d.title, d.price, d.stock, d.tag, d.description], [null, null, null, null, null]);
});

test('amounts are read the way Nigerians say them', () => {
  for (const [text, n] of [['450k', 450000], ['₦450,000', 450000], ['1.2m', 1200000], ['1.2 million', 1200000], ['450 thousand', 450000], ['2,500', 2500]] as const) {
    assert.ok(amountsSaid(text).has(n), text);
  }
});

test('phone numbers never reach the model, and bad replies or limits fail cleanly', async () => {
  let seen = '';
  await draftListingFromVoice('seller', { text: 'Samsung A15, 180k, call me 08035551234' }, async t => { seen = t; return '{}'; }, allow);
  assert.doesNotMatch(seen, /08035551234/);
  await assert.rejects(draftListingFromVoice('seller', { text: said }, async () => 'not json', allow), /VOICE_UNAVAILABLE/);
  await assert.rejects(draftListingFromVoice('seller', { text: said }, async () => '{}', async () => false), /TOO_MANY/);
  await assert.rejects(draftListingFromVoice('seller', { text: 'x'.repeat(700) }, async () => '{}', allow), /INVALID_TEXT/);
});
