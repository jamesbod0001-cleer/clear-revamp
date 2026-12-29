import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { storefrontCustomers, storefrontSalesFunnel } from '../functions/shared/storefront-customers';

test('shop customer counts use genuine completed orders and show only a short name, orders, last date and spend', async () => {
  const db = new FakeDb();
  db.seed('User', { id: 'repeat', legalFirstName: 'Amaka', legalLastName: 'Okafor', phoneNumber: '+2348000000000', email: 'a@example.com' });
  const base = { recipientId: 'seller', storefrontListingId: 'listing', status: 'RELEASED' };
  db.seed('Agreement', { ...base, id: 'a', senderId: 'repeat', createdAt: '2026-10-03T00:00:00Z', fundedAt: '2026-10-03T00:00:00Z', amount: 60000 });
  db.seed('Agreement', { ...base, id: 'b', senderId: 'repeat', createdAt: '2026-10-04T00:00:00Z', fundedAt: '2026-10-04T00:00:00Z', amount: 58000 });
  db.seed('Agreement', { ...base, id: 'c', senderId: 'inactive', createdAt: '2026-05-01T00:00:00Z' });
  db.seed('Agreement', { ...base, id: 'd', senderId: 'too-old', createdAt: '2024-05-01T00:00:00Z' });
  db.seed('Agreement', { ...base, id: 'e', senderId: 'refunded', createdAt: '2026-10-04T00:00:00Z', statusReason: 'SPLIT:30' });
  db.seed('Agreement', { ...base, id: 'f', senderId: 'unpaid', createdAt: '2026-10-04T00:00:00Z', status: 'AWAITING_FUNDING' });
  db.seed('Agreement', { ...base, id: 'g', senderId: 'other-shop', createdAt: '2026-10-04T00:00:00Z', recipientId: 'different' });
  assert.deepEqual(await storefrontCustomers(db.client(), 'seller', Date.parse('2026-11-22T00:00:00Z')),
    { buyers: 2, repeatBuyers: 1, quietBuyers: 1,
      repeat: [{ name: 'Amaka O.', orders: 2, lastAt: '2026-10-04T00:00:00.000Z', spent: 118000 }],
      quiet: [{ name: 'A buyer', orders: 1, lastAt: '2026-05-01T00:00:00.000Z', spent: 0 }] });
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
