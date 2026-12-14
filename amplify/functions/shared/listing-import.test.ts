import test from 'node:test';
import assert from 'node:assert/strict';
import { cleanDraft, importFromLink, importFromPictures, importPrice } from './listing-import';
import { IMAGE_MAX_BASE64, meteredInference } from './ai-cost-controls';
import { CostStore } from '../../test-support/cost-store';

const me = 'storefronts/eu-west-1:me/import/';
const client = { models: { User: { get: async () => ({ data: { identityId: 'eu-west-1:me' } }) } } };
const picture = { bytes: new Uint8Array([1, 2, 3]), mime: 'image/jpeg' };
const says = (answer: object) => async () => JSON.stringify(answer);
const always = async () => true;

test('a draft is tidied: phone numbers go, and a price is kept only when it is one', () => {
  assert.deepEqual(cleanDraft({ product: true, title: 'Call 08031234567 for wig', price: '45,000', description: 'DM @kemihair to order. Soft human hair.', category: 'physical_goods' }, 'k'),
    { title: 'Call for wig', price: 45000, description: 'DM to order. Soft human hair.', category: 'physical_goods', photoKey: 'k' });
  assert.equal(cleanDraft({ title: 'Bone straight wig', price: 'DM for price' })!.price, null);
  assert.equal(importPrice('45k'), 45000);
  assert.equal(importPrice('₦1.2m'), 1_200_000);
  assert.equal(importPrice(50), null, 'below the smallest listing price');
  assert.equal(importPrice('2 for 5000'), null);
  assert.equal(cleanDraft({ title: 'ab' }), null);
});

test('a picture with no product gives no invented listing', async () => {
  const r = await importFromPictures(client, 'me', { keys: [`${me}1.jpg`] }, { read: async () => picture, infer: says({ product: false, title: 'Selfie', price: 5000 }), limit: always });
  assert.deepEqual(r, { drafts: [], skipped: [{ key: `${me}1.jpg`, reason: 'NOT_A_PRODUCT' }] });
});

test('each picture gives one draft with the picture as its photo, in the order chosen', async () => {
  const titles: Record<number, string> = { 1: 'Curly wig', 2: 'Bone straight 22 inches' };
  const r = await importFromPictures(client, 'me', { keys: [`${me}1.jpg`, `${me}2.jpg`] },
    { read: async key => ({ ...picture, bytes: new Uint8Array([Number(key.at(-5))]) }), infer: async p => JSON.stringify({ product: true, title: titles[p.bytes[0]], price: p.bytes[0] === 1 ? 30000 : null }), limit: always });
  assert.deepEqual(r.drafts.map(d => [d.title, d.price, d.photoKey]), [['Curly wig', 30000, `${me}1.jpg`], ['Bone straight 22 inches', null, `${me}2.jpg`]]);
});

test('only the seller’s own pictures are read, a couple at a time, and 30 a day', async () => {
  const deps = { read: async () => picture, infer: says({ product: true, title: 'Wig' }), limit: always };
  await assert.rejects(importFromPictures(client, 'me', { keys: ['storefronts/eu-west-1:other/import/1.jpg'] }, deps), /INVALID_MEDIA_KEY/);
  await assert.rejects(importFromPictures(client, 'me', { keys: [`${me}1.jpg`, `${me}2.jpg`, `${me}3.jpg`] }, deps), /TOO_MANY_PICTURES/);
  await assert.rejects(importFromPictures(client, 'me', { keys: [] }, deps), /INVALID_PICTURES/);
  let used = 0;
  const thirty = async () => ++used <= 30;
  for (let i = 0; i < 15; i++) await importFromPictures(client, 'me', { keys: [`${me}a.jpg`, `${me}b.jpg`] }, { ...deps, limit: thirty });
  await assert.rejects(importFromPictures(client, 'me', { keys: [`${me}c.jpg`] }, { ...deps, limit: thirty }), /IMPORT_LIMIT\|You’ve imported 30 pictures today/);
});

test('import reports failure when AI is unavailable, and still returns the others', async () => {
  const r = await importFromPictures(client, 'me', { keys: [`${me}1.jpg`, `${me}2.png`] },
    { read: async key => key.endsWith('.png') ? { ...picture, mime: 'image/png' } : picture,
      infer: async p => { if (p.mime === 'image/png') throw new Error('AI_GLOBAL_LIMIT'); return JSON.stringify({ product: true, title: 'Curly wig' }); }, limit: always });
  assert.deepEqual(r.drafts.map(d => d.title), ['Curly wig']);
  assert.deepEqual(r.skipped, [{ key: `${me}2.png`, reason: 'UNAVAILABLE' }]);
  const none = await importFromPictures(client, 'me', { keys: [`${me}1.jpg`] }, { read: async () => null, infer: says({}), limit: always });
  assert.deepEqual(none.skipped, [{ key: `${me}1.jpg`, reason: 'UNREADABLE' }]);
  assert.deepEqual((await importFromPictures(client, 'me', { keys: [`${me}1.jpg`] }, { read: async () => picture, infer: null, limit: always })).skipped[0].reason, 'UNAVAILABLE');
});

test('a public page gives drafts without pictures; a page that cannot be read gives none', async () => {
  const html = `<script type="application/ld+json">${JSON.stringify([{ '@type': 'Product', name: 'Curly wig', offers: { price: '30000' } }, { '@type': 'Product', name: 'Curly wig', offers: { price: '31000' } }, { '@type': 'Product', name: '08031234567' }])}</script>`;
  const r = await importFromLink('me', { url: 'kemihair.com/shop' }, async url => ({ url, type: 'text/html', body: html }), always);
  assert.deepEqual(r.drafts, [{ title: 'Curly wig', price: 30000, description: null, category: 'physical_goods', photoKey: null }]);
  assert.deepEqual(await importFromLink('me', { url: 'https://instagram.com/kemihair' }, async () => null, always), { drafts: [] });
  await assert.rejects(importFromLink('me', { url: '' }, async () => null, always), /INVALID_LINK/);
  await assert.rejects(importFromLink('me', { url: 'kemihair.com' }, async () => null, async () => false), /IMPORT_LIMIT/);
});

test('the AI allowance takes one picture from Import products only, and prices it by size, not bytes', async () => {
  const image = (chars: number) => ({ type: 'image', source: { type: 'base64', media_type: 'image/jpeg', data: 'A'.repeat(chars) } });
  const request = (content: any[]) => ({ model: 'eu.anthropic.claude-haiku-4-5-20251001-v1:0', max_tokens: 300, messages: [{ role: 'user', content }] });
  const ok = async () => ({ usage: { input_tokens: 1500, output_tokens: 100 }, content: [] });
  const s = new CostStore();
  // 400,000 characters of picture would fail the 200,000-byte text limit if it were counted as text.
  await meteredInference(request([image(400_000)]), ok, 'LISTING_IMAGE', s, 'ai');
  await assert.rejects(meteredInference(request([image(1000)]), ok, 'LISTING', s, 'ai'), /AI_INPUT_LIMIT/);
  await assert.rejects(meteredInference(request([image(1000)]), ok, 'SUPPORT', s, 'ai'), /AI_INPUT_LIMIT/);
  await assert.rejects(meteredInference(request([image(1000), image(1000)]), ok, 'LISTING_IMAGE', s, 'ai'), /AI_INPUT_LIMIT/);
  await assert.rejects(meteredInference(request([image(IMAGE_MAX_BASE64 + 1)]), ok, 'LISTING_IMAGE', s, 'ai'), /AI_INPUT_LIMIT/);
  await assert.rejects(meteredInference(request([{ type: 'document', source: {} }]), ok, 'LISTING_IMAGE', s, 'ai'), /AI_INPUT_LIMIT/);
});
