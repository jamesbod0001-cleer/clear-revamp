import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { GetCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
import { FakeDb } from '../test-support/fake-backend';
import { upsertBundle, assertBundleAvailable } from '../functions/shared/storefront-bundles';
import { storefrontStockStore } from '../functions/shared/storefront-stock';

const db = new FakeDb();
const client = db.client() as any;
const now = '2026-11-26T10:00:00.000Z';
const store = { id: 'st', ownerId: 'seller' };

beforeEach(() => {
  db.tables.clear();
  db.seed('Listing', { id: 'phone', ownerId: 'seller', storefrontId: 'st', title: 'Phone', price: 300000, category: 'physical_goods', active: true, stock: 3, deliveryMethods: ['COURIER', 'MEETUP'] });
  db.seed('Listing', { id: 'case', ownerId: 'seller', storefrontId: 'st', title: 'Case', price: 10000, category: 'physical_goods', active: true, stock: 10, deliveryMethods: ['MEETUP'] });
  db.seed('Listing', { id: 'charger', ownerId: 'seller', storefrontId: 'st', title: 'Charger', price: 15000, category: 'physical_goods', active: true, stock: null });
  db.seed('Listing', { id: 'theirs', ownerId: 'other', storefrontId: 'x', title: 'Not mine', price: 5000, category: 'physical_goods', active: true });
});

test('a bundle is the seller’s own items, cheaper than buying them apart, with shared delivery only', async () => {
  const items = [{ listingId: 'phone', quantity: 1 }, { listingId: 'case', quantity: 2 }];
  await assert.rejects(upsertBundle(client, 'seller', store, { title: 'Starter kit', price: 320000, items }, now), /BUNDLE_PRICE/);
  await assert.rejects(upsertBundle(client, 'seller', store, { title: 'Kit', price: 1000, items: [{ listingId: 'phone' }, { listingId: 'theirs' }] }, now), /INVALID_BUNDLE/);
  await assert.rejects(upsertBundle(client, 'seller', store, { title: 'Kit', price: 1000, items: [{ listingId: 'phone' }] }, now), /INVALID_BUNDLE/);
  const { id } = await upsertBundle(client, 'seller', store, { title: 'Starter kit', price: 310000, items }, now);
  const b = db.table('Listing').get(id)!;
  assert.deepEqual(b.bundleItems, items);
  assert.equal(b.stock, null);
  assert.deepEqual(b.deliveryMethods, ['MEETUP']);
  await assert.rejects(upsertBundle(client, 'seller', store, { title: 'Bundle of bundles', price: 100, items: [{ listingId: id }, { listingId: 'case' }] }, now), /INVALID_BUNDLE/);
});

test('checkout refuses a bundle when any item lacks stock', async () => {
  const bundle = { ownerId: 'seller', bundleItems: [{ listingId: 'phone', quantity: 1 }, { listingId: 'case', quantity: 2 }] };
  await assertBundleAvailable(client, bundle, 3);
  await assert.rejects(assertBundleAvailable(client, bundle, 4), /OUT_OF_STOCK/);
  db.seed('Listing', { ...db.table('Listing').get('case'), active: false });
  await assert.rejects(assertBundleAvailable(client, bundle, 1), /UNAVAILABLE/);
});

/** Applies TransactWrite items to the fake tables, enforcing #stock = :stock conditions like DynamoDB. */
function executor() {
  return async (command: GetCommand | TransactWriteCommand) => {
    if (command instanceof GetCommand) {
      const table = command.input.TableName === 'Agreement' ? 'Agreement' : 'Listing';
      return { Item: structuredClone(db.table(table).get(command.input.Key!.id as string)) };
    }
    const items = command.input.TransactItems!;
    for (const it of items) {
      const op = (it.Update ?? it.ConditionCheck)!;
      const row = db.table(op.TableName === 'Agreement' ? 'Agreement' : 'Listing').get(op.Key!.id as string);
      const v = op.ExpressionAttributeValues ?? {};
      if (':stock' in v && row?.stock !== v[':stock']) throw new Error('ConditionalCheckFailed');
      if (':old' in v && row?.status !== v[':old']) throw new Error('ConditionalCheckFailed');
    }
    for (const it of items) {
      const u = it.Update;
      if (!u) continue;
      const table = u.TableName === 'Agreement' ? 'Agreement' : 'Listing';
      const row = db.table(table).get(u.Key!.id as string)!;
      const v = u.ExpressionAttributeValues!;
      if (':remaining' in v) row.stock = v[':remaining'];
      if (':restored' in v) row.stock = v[':restored'];
      if (/storefrontStockRestoredAt/.test(u.UpdateExpression!)) row.storefrontStockRestoredAt = v[':now'];
      for (const [alias, field] of Object.entries(u.ExpressionAttributeNames ?? {})) if (alias.startsWith('#f')) row[field] = v[alias.replace('#f', ':v')];
    }
  };
}

test('paying for a bundle reserves each tracked item, and a full refund puts exactly that back', async () => {
  db.seed('Listing', { id: 'kit', ownerId: 'seller', active: true, stock: null, bundleItems: [{ listingId: 'phone', quantity: 1 }, { listingId: 'case', quantity: 2 }, { listingId: 'charger', quantity: 1 }] });
  db.seed('Agreement', { id: 'a1', status: 'AWAITING_FUNDING', storefrontListingId: 'kit', storefrontQuantity: 2, currency: 'NGN' });
  const stock = storefrontStockStore(executor() as any, 'Agreement', 'Listing');
  assert.equal(await stock.settle(db.table('Agreement').get('a1') as any, { status: 'IN_PROGRESS' }, { status: 'CANCELLED', cancelReason: 'STOCK_UNAVAILABLE' }), true);
  assert.equal(db.table('Listing').get('phone')!.stock, 1);
  assert.equal(db.table('Listing').get('case')!.stock, 6);
  assert.equal(db.table('Listing').get('charger')!.stock, null, 'untracked items are not counted');
  const a = db.table('Agreement').get('a1')!;
  assert.equal(a.storefrontStockReserved, true);
  assert.deepEqual(JSON.parse(a.storefrontReservedItems), [{ listingId: 'phone', quantity: 2 }, { listingId: 'case', quantity: 4 }]);

  db.seed('Agreement', { ...a, status: 'CANCELLED', cancelReason: 'BUYER_BEFORE_SHIP' });
  await stock.restoreAfterRefund({ status: 'SUCCESSFUL', agreementId: 'a1', cancelReason: 'BUYER_BEFORE_SHIP', currency: 'NGN', amount: 620000, paidAmount: 620000 });
  assert.equal(db.table('Listing').get('phone')!.stock, 3);
  assert.equal(db.table('Listing').get('case')!.stock, 10);
  await stock.restoreAfterRefund({ status: 'SUCCESSFUL', agreementId: 'a1', cancelReason: 'BUYER_BEFORE_SHIP', currency: 'NGN', amount: 620000, paidAmount: 620000 });
  assert.equal(db.table('Listing').get('phone')!.stock, 3, 'a repeated refund event restores nothing twice');
});

test('a bundle whose item sold out in the meantime is cancelled without touching stock', async () => {
  db.seed('Listing', { id: 'kit', ownerId: 'seller', active: true, stock: null, bundleItems: [{ listingId: 'phone', quantity: 2 }, { listingId: 'case', quantity: 1 }] });
  db.seed('Agreement', { id: 'a2', status: 'AWAITING_FUNDING', storefrontListingId: 'kit', storefrontQuantity: 2, currency: 'NGN' });
  const stock = storefrontStockStore(executor() as any, 'Agreement', 'Listing');
  assert.equal(await stock.settle(db.table('Agreement').get('a2') as any, { status: 'IN_PROGRESS' }, { status: 'CANCELLED', cancelReason: 'STOCK_UNAVAILABLE' }), false);
  assert.equal(db.table('Agreement').get('a2')!.status, 'CANCELLED');
  assert.equal(db.table('Listing').get('phone')!.stock, 3);
});
