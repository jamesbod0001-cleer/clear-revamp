import assert from 'node:assert/strict';
import test from 'node:test';
import { reorderInfo } from './reorder';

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
