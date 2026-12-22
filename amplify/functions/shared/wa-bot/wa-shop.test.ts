import test from 'node:test';
import assert from 'node:assert/strict';
import { floorProblem, listingFloor, listingFloors, setListingFloor } from './listing-floor';
import { setShopAva, shopAvaSettings, testAvaTurn, testOfferAmount, waitingOffer, waShopHome } from './wa-shop';

const NOW = Date.parse('2026-12-21T10:00:00Z');
const sneakers = { id: 'l1', ownerId: 'seller', storefrontId: 'shop', title: 'Classic white sneakers', price: 25000, stock: 3, active: true, category: 'physical_goods', createdAt: '2026-12-01' };
const canvas = { id: 'l2', ownerId: 'seller', storefrontId: 'shop', title: 'Canvas low-tops', price: 18000, stock: null, active: true, category: 'physical_goods', createdAt: '2026-12-02' };
const bundle = { ...canvas, id: 'l3', title: 'Pair deal', bundleItems: [{ listingId: 'l1', quantity: 1 }, { listingId: 'l2', quantity: 1 }] };
const shop = { id: 'shop', ownerId: 'seller', handle: 'amakas-kicks', name: 'Amaka’s Kicks', status: 'LIVE' };

/** A fake data client: Listing rows and a ListingFloor table that records writes. */
function fake(listings: any[], floors: Record<string, any> = {}) {
  const writes: string[] = [];
  const client = { models: {
    Listing: {
      get: async ({ id }: any) => ({ data: listings.find(l => l.id === id) ?? null }),
      listingsByStorefront: async ({ storefrontId }: any) => ({ data: listings.filter(l => l.storefrontId === storefrontId) }),
    },
    ListingFloor: {
      get: async ({ listingId }: any) => ({ data: floors[listingId] ?? null }),
      listingFloorsByStorefront: async ({ storefrontId }: any) => ({ data: Object.values(floors).filter((f: any) => f.storefrontId === storefrontId) }),
      create: async (input: any) => { writes.push('create'); floors[input.listingId] = input; return { data: input }; },
      update: async (input: any) => { writes.push('update'); floors[input.listingId] = input; return { data: input }; },
      delete: async ({ listingId }: any) => { writes.push('delete'); delete floors[listingId]; return { data: { listingId } }; },
    },
  } };
  return { client, floors, writes };
}

/** The chat store's records and settings, in memory. */
function wa(records: Record<string, any> = {}) {
  const paused = new Set<string>();
  const settings: Record<string, any> = {};
  return { paused, settings,
    avaPaused: async (id: string) => paused.has(id),
    setAvaPaused: async (id: string, on: boolean) => { if (on) paused.add(id); else paused.delete(id); },
    shopSettings: async (id: string) => settings[id] ?? null,
    setShopSettings: async (id: string, s: any) => { settings[id] = s; },
    record: async (id: string) => records[id] ?? null };
}

test('a lowest price is whole naira, from the listing minimum up to the price', () => {
  assert.equal(floorProblem(22000, 25000), '');
  assert.equal(floorProblem(25000, 25000), '');
  assert.match(floorProblem(26000, 25000), /can’t be more than/);
  assert.match(floorProblem(50, 25000), /at least ₦100/);
  assert.match(floorProblem(22000.5, 25000), /whole naira/);
  assert.match(floorProblem('22000', 25000), /whole naira/);
  assert.match(floorProblem(22000, null), /no fixed price/);
});

test('setListingFloor keeps, changes and clears the floor of the seller’s own item only', async () => {
  const { client, floors, writes } = fake([sneakers, bundle, { ...canvas, ownerId: 'someone-else' }]);
  assert.equal(await setListingFloor(client, 'seller', 'l1', 22000, NOW), 22000);
  assert.deepEqual(floors.l1, { listingId: 'l1', storefrontId: 'shop', ownerId: 'seller', floor: 22000 });
  assert.equal(await listingFloor(client, 'l1'), 22000);
  assert.equal(await setListingFloor(client, 'seller', 'l1', 21000, NOW), 21000);
  assert.deepEqual(writes, ['create', 'update']);
  assert.deepEqual(await listingFloors(client, 'shop'), { l1: 21000 });
  await assert.rejects(setListingFloor(client, 'seller', 'l1', 30000, NOW), /INVALID_FLOOR\|The lowest price can’t be more/);
  await assert.rejects(setListingFloor(client, 'seller', 'l2', 10000, NOW), /NOT_FOUND/, 'not their item');
  await assert.rejects(setListingFloor(client, 'seller', 'l3', 10000, NOW), /INVALID_FLOOR\|A bundle/);
  await assert.rejects(setListingFloor(client, 'seller', '../x', 10000, NOW), /NOT_FOUND/);
  assert.equal(await setListingFloor(client, 'seller', 'l1', null, NOW), null);
  assert.equal(await listingFloor(client, 'l1'), null);
  assert.equal(await listingFloor(client, 'missing'), null);
});

test('a running price drop is the price a floor must stay under', async () => {
  const drop = { ...sneakers, priceDropAmount: 20000, priceDropEndsAt: '2026-12-25T00:00:00Z' };
  const { client } = fake([drop]);
  await assert.rejects(setListingFloor(client, 'seller', 'l1', 22000, NOW), /INVALID_FLOOR/);
  assert.equal(await setListingFloor(client, 'seller', 'l1', 19000, NOW), 19000);
});

test('Ava settings: defaults, only the fields sent change, answering is the chat’s PAUSE AVA', async () => {
  const store = wa();
  assert.deepEqual(await shopAvaSettings(store, 'shop'), { bargain: true, maxDiscountPct: 10 });
  assert.deepEqual(await setShopAva(store, 'shop', { maxDiscountPct: 5 }), { avaOn: true, settings: { bargain: true, maxDiscountPct: 5 } });
  assert.deepEqual(await setShopAva(store, 'shop', { avaOn: false }), { avaOn: false, settings: { bargain: true, maxDiscountPct: 5 } });
  assert.ok(store.paused.has('shop'));
  assert.deepEqual((await setShopAva(store, 'shop', { bargain: false, avaOn: true })).settings, { bargain: false, maxDiscountPct: 5 });
  assert.ok(!store.paused.has('shop'));
  await assert.rejects(setShopAva(store, 'shop', { maxDiscountPct: 50 }), /INVALID_SETTING/);
  await assert.rejects(setShopAva(store, 'shop', { avaOn: 'yes' }), /INVALID_SETTING/);
});

test('the offer waiting is the seller’s latest still-open one', async () => {
  const offer = { ref: 'ABC234', sellerId: 'seller', buyerId: 'b', title: 'Classic white sneakers', price: 20000, listPrice: 25000, status: 'OPEN' };
  assert.deepEqual(await waitingOffer(wa({ 'WAOFFERLAST#seller': { ref: 'ABC234' }, 'WAOFFER#ABC234': offer }), 'seller'),
    { ref: 'ABC234', title: 'Classic white sneakers', price: 20000, listPrice: 25000 });
  assert.equal(await waitingOffer(wa({ 'WAOFFERLAST#seller': { ref: 'ABC234' }, 'WAOFFER#ABC234': { ...offer, status: 'COUNTERED' } }), 'seller'), null);
  assert.equal(await waitingOffer(wa({ 'WAOFFERLAST#seller': { ref: 'ABC234' }, 'WAOFFER#ABC234': { ...offer, sellerId: 'other' } }), 'seller'), null);
  assert.equal(await waitingOffer(wa(), 'seller'), null);
});

test('the home lists what Ava sells with stock and lowest price, and the next thing to do', async () => {
  const { client } = fake([sneakers, canvas, bundle, { ...canvas, id: 'l4', active: false }], { l1: { listingId: 'l1', storefrontId: 'shop', ownerId: 'seller', floor: 22000 } });
  const home: any = await waShopHome({ client, wa: wa(), toPack: async () => [{ id: 'a1', item: 'Canvas low-tops' }], now: NOW }, 'seller', shop);
  assert.deepEqual(home.shop, { id: 'shop', handle: 'amakas-kicks', name: 'Amaka’s Kicks', status: 'LIVE' });
  assert.equal(home.avaOn, true);
  assert.deepEqual(home.items.map((i: any) => [i.id, i.price, i.stock, i.floor]), [['l2', 18000, null, null], ['l1', 25000, 3, 22000]]);
  assert.deepEqual(home.toPack, { count: 1, first: { id: 'a1', item: 'Canvas low-tops' } });
  assert.equal(home.offer, null);
  assert.deepEqual(await waShopHome({ client, wa: wa(), toPack: async () => [] }, 'seller', null), { shop: null });
});

test('a pretend buyer’s offer is read from plain words', () => {
  assert.equal(testOfferAmount('Give me for ₦15,000'), 15000);
  assert.equal(testOfferAmount('I fit pay 12k'), 12000);
  assert.equal(testOfferAmount('15000'), 15000);
  assert.equal(testOfferAmount('Do you have size 43?'), null);
});

test('in the test chat an offer is never agreed, and the seller sees how it sits against the lowest price', async () => {
  const { client } = fake([sneakers], { l1: { listingId: 'l1', storefrontId: 'shop', ownerId: 'seller', floor: 22000 } });
  const session = { step: 'shop_scope', draft: { handle: 'amakas-kicks', items: ['l1'] } };
  const low = await testAvaTurn({ client, base: 'https://cleer.example', wa: wa(), now: NOW }, shop, 'Give me for 15000', session);
  assert.equal(low.reply, 'I can’t agree that price myself. I’ve asked the seller and will reply here.');
  // Lowest ₦22,000, but the default biggest discount (10%) of ₦25,000 is stricter: Ava's limit is ₦22,500.
  assert.deepEqual(low.note, { kind: 'belowFloor', floor: 22500, price: 25000 });
  const near = await testAvaTurn({ client, base: 'https://cleer.example', wa: wa(), now: NOW }, shop, 'I fit pay 23000', session);
  assert.equal(near.note?.kind, 'atFloor');
  const full = await testAvaTurn({ client, base: 'https://cleer.example', wa: wa(), now: NOW }, shop, 'offer 25000', session);
  assert.match(full.reply, /You can order it at that price/);
  const noItem = await testAvaTurn({ client, base: 'https://cleer.example', wa: wa(), now: NOW }, shop, '15000', null);
  assert.match(noItem.reply, /Which item/);
  const draft = await testAvaTurn({ client, base: 'https://cleer.example', wa: wa(), now: NOW }, { ...shop, status: 'DRAFT' }, 'hi', null);
  assert.match(draft.reply, /when your shop is live/);
});
