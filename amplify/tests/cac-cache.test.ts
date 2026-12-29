import test from 'node:test';
import assert from 'node:assert/strict';
import { cachedCac, saveCac, CAC_CACHE_SECONDS } from '../functions/shared/cac-cache';

/** A tiny in-memory stand-in for the DynamoDB document client. */
function fakeStore() {
  const items = new Map<string, any>();
  return { items, send: async (cmd: any) => {
    const input = cmd.input;
    if (input.Item) { items.set(input.Item.id, input.Item); return {}; }
    return { Item: items.get(input.Key.id) };
  } };
}

test('a CAC answer is reused for the same number until it expires, without the directors list', async () => {
  const store = fakeStore(); const now = Date.parse('2026-12-01T10:00:00Z');
  assert.equal(await cachedCac('RC', '123456', store, 't', now), null);
  await saveCac('RC', '123456', { found: true, name: 'ACME LTD', status: 'ACTIVE', people: [{ name: 'A B', role: 'director' }] }, store, 't', now);
  assert.equal(store.items.get('CAC#RC#123456').people, undefined, 'directors are never stored');
  assert.deepEqual(await cachedCac('RC', '123456', store, 't', now + 60_000), { found: true, name: 'ACME LTD', status: 'ACTIVE' });
  assert.equal(await cachedCac('BN', '123456', store, 't', now), null, 'BN and RC numbers are cached apart');
  assert.equal(await cachedCac('RC', '123456', store, 't', now + CAC_CACHE_SECONDS * 1000), null, 'expired answers are not used');
});

test('cache trouble never blocks a lookup', async () => {
  const broken = { send: async () => { throw Object.assign(new Error('x'), { name: 'AccessDeniedException' }); } };
  assert.equal(await cachedCac('RC', '1', broken, 't'), null);
  await saveCac('RC', '1', { found: false }, broken, 't');
  assert.equal(await cachedCac('RC', '1', fakeStore(), undefined), null);
});
