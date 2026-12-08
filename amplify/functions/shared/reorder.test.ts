import assert from 'node:assert/strict';
import test from 'node:test';
import { buyAgain, reorderInfo } from './reorder';
import { RULES } from './rules';

const NOW = Date.parse('2026-12-08T10:00:00Z');
function client(over: { deal?: any; listing?: any; shop?: any; owner?: any } = {}) {
  const deal = { id: 'd1', senderId: 'buyer', recipientId: 'u1', status: 'RELEASED', storefrontListingId: 'l1', amount: 84500, deliveryFee: 2500,
    releasedAt: '2026-11-08T09:00:00Z', ...over.deal };
  const listing = { id: 'l1', storefrontId: 's1', title: 'Rice, 50kg bag, long grain', price: 84000, stock: 12, active: true, category: 'physical_goods',
    deliveryMethods: ['RIDER', 'COURIER', 'ODD'], ...over.listing };
  const shop = { id: 's1', handle: 'halima-foods', name: 'Halima Foods', ownerId: 'u1', status: 'LIVE', offerPickup: true, courierReady: true, ...over.shop };
  const owner = { id: 'u1', kycTier: 'BUSINESS', accountStatus: 'ACTIVE', trustScore: 91, ...over.owner };
  return { models: {
    Agreement: { get: async () => ({ data: deal }) },
    Listing: { get: async () => ({ data: listing }) },
    Storefront: { get: async () => ({ data: shop }) },
    User: { get: async () => ({ data: owner }) },
  } };
}

test('Back-2-Reorder: the buyer sees today’s price beside what they paid for the item', async () => {
  const r: any = await reorderInfo(client(), 'buyer', { agreementId: 'd1' }, NOW);
  assert.equal(r.reorderable, true);
  assert.equal(r.lastPrice, 82000);
  assert.equal(r.price, 84000);
  assert.equal(r.available, true);
  assert.equal(r.trust, 91);
  assert.deepEqual(r.delivery, ['COURIER', 'RIDER']);
  assert.equal(r.handle, 'halima-foods');
  assert.equal(r.lastAt, '2026-11-08T09:00:00Z');
  const sale: any = await reorderInfo(client({ listing: { priceDropAmount: 80000, priceDropEndsAt: '2026-12-09T00:00:00Z' } }), 'buyer', { agreementId: 'd1' }, NOW);
  assert.equal(sale.price, 80000);
});

test('only the buyer of a released shop order can reorder; a closed shop or empty stock is not available', async () => {
  await assert.rejects(reorderInfo(client(), 'seller-or-stranger', { agreementId: 'd1' }, NOW), /NOT_FOUND/);
  await assert.rejects(reorderInfo(client(), 'buyer', { agreementId: '../x' }, NOW), /NOT_FOUND/);
  assert.deepEqual(await reorderInfo(client({ deal: { status: 'FUNDED' } }), 'buyer', { agreementId: 'd1' }, NOW), { reorderable: false });
  assert.deepEqual(await reorderInfo(client({ deal: { storefrontListingId: null } }), 'buyer', { agreementId: 'd1' }, NOW), { reorderable: false });
  assert.equal(((await reorderInfo(client({ listing: { stock: 0 } }), 'buyer', { agreementId: 'd1' }, NOW)) as any).available, false);
  assert.equal(((await reorderInfo(client({ shop: { status: 'PAUSED' } }), 'buyer', { agreementId: 'd1' }, NOW)) as any).available, false);
  const frozen: any = await reorderInfo(client({ owner: { accountStatus: 'FROZEN' } }), 'buyer', { agreementId: 'd1' }, NOW);
  assert.equal(frozen.available, false);
  assert.equal(frozen.trust, null);
});

/** A buyer's history: each deal has its own listing unless it names one. */
function history(deals: Record<string, any>, listings: Record<string, any> = {}) {
  return { models: {
    Agreement: { get: async ({ id }: any) => ({ data: deals[id] ? { id, senderId: 'buyer', recipientId: 'u1', status: 'RELEASED', storefrontListingId: `l-${id}`, amount: 5000, releasedAt: '2026-11-08T09:00:00Z', ...deals[id] } : null }) },
    Listing: { get: async ({ id }: any) => ({ data: { id, storefrontId: 's1', title: `Item ${id}`, price: 3000, active: true, category: 'physical_goods', deliveryMethods: [], ...listings[id] } }) },
    Storefront: { get: async () => ({ data: { id: 's1', handle: 'sunny-cuts', name: 'Sunny Cuts', ownerId: 'u1', status: 'LIVE' } }) },
    User: { get: async () => ({ data: { id: 'u1', kycTier: 'NIN', accountStatus: 'ACTIVE', trustScore: 80 } }) },
  } };
}

test('Back-1-Home: Buy again offers only shop orders that can be bought today, one per listing, newest first', async () => {
  const c = history({
    a: {}, // a shop order: offered
    b: { storefrontListingId: null }, // a deal between two people: nothing to order again
    c: { senderId: 'someone-else' }, // not the caller's deal
    d: { storefrontListingId: 'l-a' }, // the same listing as "a": offered once
    e: { status: 'FUNDED' }, // not finished
    f: {}, // sold out today
    g: {},
  }, { 'l-f': { stock: 0 } });
  const r = await buyAgain(c, 'buyer', { agreementIds: ['a', 'b', 'c', 'missing', 'd', 'e', 'f', 'g', 7, null] }, NOW);
  assert.deepEqual(r.items.map((i: any) => i.agreementId), ['a', 'g']);
  assert.equal(r.items[0].storeName, 'Sunny Cuts');
  assert.equal(r.items[0].price, 3000);
  assert.equal(r.items[0].lastPrice, 5000);
  assert.deepEqual(await buyAgain(c, 'buyer', {}, NOW), { items: [] });
  assert.deepEqual(await buyAgain(c, 'buyer', { agreementIds: 'a' }, NOW), { items: [] });
});

test('Buy again stops at the number Home shows and looks at no more deals than the rule allows', async () => {
  const many = Object.fromEntries(Array.from({ length: 30 }, (_, i) => [`d${i}`, {}]));
  let looked = 0;
  const c = history(many);
  const get = c.models.Agreement.get;
  c.models.Agreement.get = async (q: any) => { looked++; return get(q); };
  const r = await buyAgain(c, 'buyer', { agreementIds: Object.keys(many) }, NOW);
  assert.equal(r.items.length, RULES.comeBack.buyAgainShown);
  assert.equal(looked, RULES.comeBack.buyAgainShown);
  // None can be ordered: every allowed candidate is looked at, and no more.
  looked = 0;
  const none = history(Object.fromEntries(Object.keys(many).map(k => [k, { storefrontListingId: null }])));
  const get2 = none.models.Agreement.get;
  none.models.Agreement.get = async (q: any) => { looked++; return get2(q); };
  assert.deepEqual(await buyAgain(none, 'buyer', { agreementIds: Object.keys(many) }, NOW), { items: [] });
  assert.equal(looked, RULES.comeBack.buyAgainCandidates);
});

test('a real failure while reading a deal is not hidden as "nothing to buy again"', async () => {
  const c = history({ a: {} });
  c.models.Agreement.get = async () => { throw new Error('database unavailable'); };
  await assert.rejects(buyAgain(c, 'buyer', { agreementIds: ['a'] }, NOW), /database unavailable/);
});
