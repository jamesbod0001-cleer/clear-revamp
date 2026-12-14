import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { cleanLabels, labelListing, labelPending, labelsOutdated } from './listing-labels';

test('labels are short lower-case phrases; a number the listing does not have is dropped', () => {
  assert.equal(cleanLabels({ type: 'Wig', names: ['Human hair', 'bone straight', 'iphone 14', 'wig'], misspellings: ['wigg'] }, 'Bone straight 22 inches'),
    'wig human hair bone straight wigg');
  assert.equal(cleanLabels({ type: 'wig', names: ['22 inches hair'] }, 'Bone straight 22 inches'), 'wig 22 inches hair');
});

test('labels never carry links, phone numbers, sentences or junk', () => {
  assert.equal(cleanLabels({ type: 'phone', names: ['call 08031234567', 'visit www.scam.com now', 'this is a very long sentence about phones', 7, null] }, 'iPhone'), 'phone call visit now');
  assert.equal(cleanLabels('not json', 'x'), '');
  assert.ok(cleanLabels({ type: 'a', names: Array.from({ length: 200 }, (_, i) => `name${String.fromCharCode(97 + i % 26)}${String.fromCharCode(97 + (i / 26 | 0))} extra words here`) }, 'x').length <= 300);
});

test('labelListing returns null when AI is unavailable', async () => {
  assert.equal(await labelListing({ title: 'Bone straight 22 inches' }, async () => { throw new Error('AI_GLOBAL_LIMIT'); }), null);
  assert.equal(await labelListing({ title: 'Bone straight 22 inches' }, async () => 'sorry, I cannot'), null);
  assert.equal(await labelListing({ title: 'Bone straight 22 inches' }, null), null);
});

test('a listing is labelled from its title, with phone numbers kept from the model', async () => {
  let sent: any;
  const labels = await labelListing({ title: 'Bone straight 22 inches', description: 'Call 08031234567' }, async listing => { sent = listing; return '```json\n{"type":"wig","names":["human hair"],"misspellings":[]}\n```'; });
  assert.equal(labels, 'wig human hair');
  assert.ok(!JSON.stringify(sent).includes('08031234567'));
});

test('labels are made again only when the title, description or kind changes', () => {
  const before = { title: 'Wig', description: 'Soft', category: 'physical_goods' };
  assert.equal(labelsOutdated(before, { ...before }), false);
  assert.equal(labelsOutdated(before, { ...before, title: 'Wig cap' }), true);
  assert.equal(labelsOutdated(before, { ...before, description: null }), true);
  assert.equal(labelsOutdated(null, before), true);
});

test('unlabelled listings are labelled a few at a time, and a failure stops the pass', async () => {
  const db = new FakeDb();
  const client = db.client() as any;
  for (const n of [1, 2, 3, 4]) db.seed('Listing', { id: `l${n}`, storefrontId: 'shop', title: `Wig ${n}`, active: true, createdAt: `2026-12-0${n}T00:00:00.000Z`, ...(n === 1 ? { searchWords: 'done' } : {}) });
  let calls = 0;
  const r = await labelPending(client, 'shop', 2, async () => { calls++; return '{"type":"wig"}'; });
  assert.deepEqual(r, { labelled: 2 });
  assert.equal(db.rows('Listing').filter((row: any) => row.searchWords === 'wig').length, 2);
  assert.equal(calls, 2);
  assert.deepEqual(await labelPending(client, 'shop', 5, async () => { throw new Error('AI_GLOBAL_LIMIT'); }), { labelled: 0 });
});
