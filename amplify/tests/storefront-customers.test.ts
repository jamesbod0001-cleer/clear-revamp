import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { storefrontCustomers, storefrontSalesFunnel } from '../functions/shared/storefront-customers';

test('shop customer counts use genuine completed orders and disclose no buyer records', async () => {
  const db = new FakeDb();
  const base = { recipientId: 'seller', storefrontListingId: 'listing', status: 'RELEASED' };
  db.seed('Agreement', { ...base, id: 'a', senderId: 'repeat', fundedAt: '2026-10-03T00:00:00Z' });
  db.seed('Agreement', { ...base, id: 'b', senderId: 'repeat', fundedAt: '2026-10-04T00:00:00Z' });
  db.seed('Agreement', { ...base, id: 'c', senderId: 'inactive', createdAt: '2026-05-01T00:00:00Z' });
  db.seed('Agreement', { ...base, id: 'd', senderId: 'too-old', createdAt: '2024-05-01T00:00:00Z' });
  db.seed('Agreement', { ...base, id: 'e', senderId: 'refunded', createdAt: '2026-10-04T00:00:00Z', statusReason: 'SPLIT:30' });
  db.seed('Agreement', { ...base, id: 'f', senderId: 'unpaid', createdAt: '2026-10-04T00:00:00Z', status: 'AWAITING_FUNDING' });
  db.seed('Agreement', { ...base, id: 'g', senderId: 'other-shop', createdAt: '2026-10-04T00:00:00Z', recipientId: 'different' });
  assert.deepEqual(await storefrontCustomers(db.client(), 'seller', Date.parse('2026-11-22T00:00:00Z')),
    { buyers: 2, repeatBuyers: 1, quietBuyers: 1 });
});

test('storefront sales use only this seller’s recent listing orders', async () => {
  const db = new FakeDb();
  const base = { recipientId: 'seller', senderId: 'buyer', storefrontListingId: 'listing', createdAt: '2026-11-01T00:00:00Z' };
  db.seed('Agreement', { ...base, id: 'paid', status: 'RELEASED', fundedAt: '2026-11-02T00:00:00Z' });
  db.seed('Agreement', { ...base, id: 'unpaid', status: 'AWAITING_FUNDING' });
  db.seed('Agreement', { ...base, id: 'other', recipientId: 'other' });
  db.seed('Agreement', { ...base, id: 'direct', storefrontListingId: null });
  db.seed('Agreement', { ...base, id: 'old', createdAt: '2026-09-01T00:00:00Z' });
  assert.deepEqual(await storefrontSalesFunnel(db.client(), 'seller', Date.parse('2026-11-22T00:00:00Z')),
    { checkouts: 2, funded: 1, awaitingPayment: 1 });
});
