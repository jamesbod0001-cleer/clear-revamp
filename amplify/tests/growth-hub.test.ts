import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { brandProfile, cleanBrand, lagosDay, recordTagOrder, recordTagView, saveBrand, shareTag, shopResults, tagResults } from '../functions/shared/growth-hub';

const store = { id: 'store1', ownerId: 'seller' };
const now = Date.parse('2026-12-21T12:00:00Z');

test('a share tag is a short lower-case slug, anything else is ignored', () => {
  assert.equal(shareTag('IG-Bio'), 'ig-bio');
  assert.equal(shareTag(' wa-status '), 'wa-status');
  assert.equal(shareTag('flyer2'), 'flyer2');
  for (const bad of ['', '-x', 'x-', 'a b', 'ig_bio', 'x'.repeat(25), 'é', null, 42, undefined]) assert.equal(shareTag(bad), null, String(bad));
});

test('views from a tagged link are counted per shop, tag and Lagos day', async () => {
  const db = new FakeDb(), client = db.client();
  assert.equal(await recordTagView(client, store, 'ig-bio', now), true);
  assert.equal(await recordTagView(client, store, 'ig-bio', now), true);
  assert.equal(await recordTagView(client, store, 'wa-status', now), true);
  // 23:30 UTC is already the next day in Lagos.
  assert.equal(lagosDay(Date.parse('2026-12-21T23:30:00Z')), '2026-12-22');
  const row = db.table('ShareTagDay').get('store1#ig-bio#2026-12-21')!;
  assert.equal(row.views, 2);
  assert.equal(row.ownerId, 'seller');
});

test('tag results count paid orders only: an unpaid, cancelled or refunded deal is not an order', async () => {
  const db = new FakeDb(), client = db.client();
  db.seed('ShareTagDay', { id: 'store1#ig-bio#2026-12-20', storefrontId: 'store1', ownerId: 'seller', tag: 'ig-bio', day: '2026-12-20', views: 9 });
  db.seed('ShareTagDay', { id: 'store1#ig-bio#2026-11-01', storefrontId: 'store1', ownerId: 'seller', tag: 'ig-bio', day: '2026-11-01', views: 50 });
  db.seed('ShareTagDay', { id: 'other#ig-bio#2026-12-20', storefrontId: 'other', ownerId: 'x', tag: 'ig-bio', day: '2026-12-20', views: 7 });
  db.seed('Agreement', { id: 'paid', status: 'FUNDED', fundedAt: '2026-12-20T10:00:00Z' });
  db.seed('Agreement', { id: 'done', status: 'RELEASED', fundedAt: '2026-12-19T10:00:00Z' });
  db.seed('Agreement', { id: 'unpaid', status: 'AWAITING_FUNDING' });
  db.seed('Agreement', { id: 'refunded', status: 'CANCELLED', fundedAt: '2026-12-20T10:00:00Z' });
  for (const [id, tag] of [['paid', 'ig-bio'], ['done', 'wa-status'], ['unpaid', 'ig-bio'], ['refunded', 'ig-bio']])
    assert.equal(await recordTagOrder(client, id, store, tag, '2026-12-20T09:00:00Z'), true);
  assert.equal(await recordTagOrder(client, 'paid', store, 'ig-bio'), false, 'once per deal');
  assert.deepEqual(await tagResults(client, 'store1', now), [
    { tag: 'ig-bio', views: 9, orders: 1, started: 3 },
    { tag: 'wa-status', views: 0, orders: 1, started: 1 },
  ]);
});

test('shop results for the last 7 days: paid, completed, value and refunded', async () => {
  const db = new FakeDb();
  const base = { recipientId: 'seller', senderId: 'buyer', storefrontListingId: 'l1', createdAt: '2026-12-19T00:00:00Z' };
  db.seed('Agreement', { ...base, id: 'a', status: 'RELEASED', fundedAt: '2026-12-19T01:00:00Z', amount: 20000 });
  db.seed('Agreement', { ...base, id: 'b', status: 'FUNDED', fundedAt: '2026-12-19T01:00:00Z', amount: 5000.5 });
  db.seed('Agreement', { ...base, id: 'c', status: 'CANCELLED', fundedAt: '2026-12-19T01:00:00Z', amount: 9000 });
  db.seed('Agreement', { ...base, id: 'd', status: 'AWAITING_FUNDING', amount: 1000 });
  db.seed('Agreement', { ...base, id: 'old', status: 'RELEASED', createdAt: '2026-11-01T00:00:00Z', amount: 1 });
  db.seed('Agreement', { ...base, id: 'direct', status: 'RELEASED', storefrontListingId: null, amount: 1 });
  assert.deepEqual(await shopResults(db.client(), 'seller', now), { days: 7, paidOrders: 2, completedOrders: 1, salesValue: 25000.5, refunded: 1 });
});

test('brand profile: tone up to 80 characters, languages only from the list', async () => {
  assert.deepEqual(cleanBrand({ tone: '  Friendly,\nshort ', languages: ['Pidgin', 'English'] }), { tone: 'Friendly, short', languages: ['English', 'Pidgin'] });
  assert.throws(() => cleanBrand({ tone: 'x'.repeat(81), languages: ['English'] }), /INVALID_TONE/);
  assert.throws(() => cleanBrand({ tone: 'ok', languages: ['Klingon'] }), /INVALID_LANGUAGE/);
  assert.throws(() => cleanBrand({ tone: 'ok', languages: [] }), /INVALID_LANGUAGE/);
  const db = new FakeDb(), client = db.client();
  assert.equal(await brandProfile(client, 'seller'), null);
  await saveBrand(client, 'seller', { tone: 'Warm', languages: ['English'] }, '2026-12-21T00:00:00Z');
  await saveBrand(client, 'seller', { tone: 'Warmer', languages: ['English', 'Yorùbá'] }, '2026-12-21T01:00:00Z');
  assert.deepEqual(await brandProfile(client, 'seller'), { tone: 'Warmer', languages: ['English', 'Yorùbá'], updatedAt: '2026-12-21T01:00:00Z' });
});
