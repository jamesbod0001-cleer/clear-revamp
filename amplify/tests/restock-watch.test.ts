import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { restockWatchAction, restockDemand, runRestockAlerts, restockStorefrontHandle } from '../functions/shared/restock-watch';

function setup() {
  const db = new FakeDb();
  db.seed('Storefront', { id: 'shop', handle: 'ade-shop', status: 'LIVE' });
  const listing = db.seed('Listing', { id: 'item', storefrontId: 'shop', ownerId: 'seller',
    active: true, stock: 0, title: 'Shoes', category: 'physical_goods' });
  db.seed('User', { id: 'buyer' });
  db.seed('User', { id: 'other' });
  return { db, listing, client: db.client() };
}

test('only the listing owner sees aggregate demand, and duplicate requests count once', async () => {
  const { db, client } = setup();
  await Promise.all([restockWatchAction(client, 'buyer', 'startRestockWatch', 'item'),
    restockWatchAction(client, 'buyer', 'startRestockWatch', 'item')]);
  assert.equal(db.rows('RestockWatch').length, 1);
  assert.deepEqual(await restockDemand(client, 'seller', 'item'), { count: 1 });
  await assert.rejects(restockDemand(client, 'other', 'item'), /NOT_FOUND/);
  assert.deepEqual(await restockWatchAction(client, 'other', 'restockWatchStatus', 'item'), { watching: false });
  await assert.rejects(restockWatchAction(client, 'seller', 'startRestockWatch', 'item'), /RESTOCK_NOT_AVAILABLE/);
});

test('a buyer who opted out gets no alert, while a live restock sends once and links to the shop', async () => {
  const { db, listing, client } = setup();
  for (const buyer of ['buyer', 'other']) await restockWatchAction(client, buyer, 'startRestockWatch', 'item');
  await restockWatchAction(client, 'other', 'stopRestockWatch', 'item');
  await runRestockAlerts(client);
  assert.equal(db.rows('Activity').length, 0);
  db.seed('Listing', { ...listing, stock: 1 });
  await Promise.all([runRestockAlerts(client), runRestockAlerts(client)]);
  await runRestockAlerts(client);
  assert.equal(db.rows('Activity').length, 1);
  assert.equal(db.rows('Activity')[0].userId, 'buyer');
  assert.equal(restockStorefrontHandle(db.rows('Activity')[0].entityId), 'ade-shop');
  db.seed('Listing', listing);
  await restockWatchAction(client, 'buyer', 'startRestockWatch', 'item');
  db.seed('Listing', { ...listing, stock: 2 });
  await runRestockAlerts(client);
  assert.equal(db.rows('Activity').length, 2);
});

test('a saved alert is recovered if the worker stopped before marking the request sent', async () => {
  const { db, listing, client } = setup();
  await restockWatchAction(client, 'buyer', 'startRestockWatch', 'item');
  db.seed('Listing', { ...listing, stock: 1 });
  await runRestockAlerts(client);
  const [watch] = db.rows('RestockWatch');
  db.seed('RestockWatch', { ...watch, state: 'SENDING' });
  db.seed('Listing', listing);
  await runRestockAlerts(client);
  assert.equal(db.rows('Activity').length, 1);
  assert.equal(db.rows('RestockWatch')[0].state, 'SENT');
});
