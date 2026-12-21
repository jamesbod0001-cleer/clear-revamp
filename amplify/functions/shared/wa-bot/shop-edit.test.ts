import test from 'node:test';
import assert from 'node:assert/strict';
import { applyShopEdit, parseShopEdit, proposeShopEdit, EDIT_CONFIRM_MS } from './shop-edit';
import { commerceRequest, commerceTurn } from './commerce-assistant';

const NOW = Date.parse('2026-12-20T10:00:00Z');
const sneakers = { id: 'l1', ownerId: 'seller', storefrontId: 'shop', title: 'White sneakers', price: 25000, stock: 3, active: true, category: 'physical_goods' };
const canvas = { id: 'l2', ownerId: 'seller', storefrontId: 'shop', title: 'Canvas bag', price: 15000, stock: null, active: true, category: 'physical_goods' };
const canvasShoe = { ...canvas, id: 'l3', title: 'Canvas shoe', price: 9000 };

test('plain words are read as a price or a number left; ordinary chat is not', () => {
  assert.deepEqual(parseShopEdit('white sneakers sold out'), { item: 'white sneakers', field: 'stock', value: 0 });
  assert.deepEqual(parseShopEdit('White Sneakers don finish.'), { item: 'White Sneakers', field: 'stock', value: 0 });
  assert.deepEqual(parseShopEdit('white sneakers 5 left'), { item: 'white sneakers', field: 'stock', value: 5 });
  assert.deepEqual(parseShopEdit('canvas now 17000'), { item: 'canvas', field: 'price', value: 17000 });
  assert.deepEqual(parseShopEdit('canvas bag is now ₦17k'), { item: 'canvas bag', field: 'price', value: 17000 });
  assert.deepEqual(parseShopEdit('change the price of canvas bag to 17,500'), { item: 'canvas bag', field: 'price', value: 17500 });
  for (const t of ['hi', 'menu', 'I need a phone', 'sold out', 'now 17000', 'my deals', 'TEST-0001', 'pay now', 'yes', '5 left']) assert.equal(parseShopEdit(t), null, t);
});

test('one item is matched and nothing changes until YES; unclear names change nothing', () => {
  const ask = proposeShopEdit({ item: 'white sneakers', field: 'stock', value: 0 }, [sneakers, canvas], false, 50, NOW);
  assert.match(ask.text, /^\*Change this item\?\*\nWhite sneakers\nIn stock: 3 left → \*sold out\*/);
  assert.deepEqual(ask.session, { step: 'shop_edit', draft: { listingId: 'l1', field: 'stock', value: 0, at: NOW } });
  const two = proposeShopEdit({ item: 'canvas', field: 'price', value: 17000 }, [sneakers, canvas, canvasShoe], false, 50, NOW);
  assert.match(two.text, /More than one item matches “canvas”:\n• Canvas bag\n• Canvas shoe/);
  assert.equal(two.session, null);
  assert.equal(proposeShopEdit({ item: 'red cap', field: 'stock', value: 0 }, [sneakers], false, 50, NOW).session, null);
  assert.match(proposeShopEdit({ item: 'canvas bag', field: 'price', value: 15000 }, [canvas], false, 50, NOW).text, /already ₦15,000/);
  // Rules the app's editor has: a floor, a new seller's cap, a running price drop, bundles.
  assert.match(proposeShopEdit({ item: 'canvas bag', field: 'price', value: 50 }, [canvas], false, 50, NOW).text, /at least ₦100/);
  assert.match(proposeShopEdit({ item: 'canvas bag', field: 'price', value: 900_000_000 }, [canvas], false, 0, NOW).text, /While your shop is new/);
  assert.match(proposeShopEdit({ item: 'canvas bag', field: 'price', value: 17000 }, [{ ...canvas, priceDropEndsAt: '2026-12-25T00:00:00Z' }], false, 50, NOW).text, /price drop running/);
  assert.match(proposeShopEdit({ item: 'canvas bag', field: 'stock', value: 2 }, [{ ...canvas, bundleItems: [{ listingId: 'l1', quantity: 1 }] }], false, 50, NOW).text, /bundle/);
});

function db(listing: any) {
  const writes: any[] = [];
  return { writes, client: { models: { Listing: { get: async () => ({ data: listing }) } },
    graphql: async ({ variables }: any) => { writes.push(variables); return { data: { updateListing: { id: variables.input.id } } }; } } };
}

test('YES writes only that field, only if the item is as it was read, and only for its owner', async () => {
  const f = db(sneakers);
  const draft = { listingId: 'l1', field: 'price', value: 30000, at: NOW };
  assert.equal(await applyShopEdit(f.client, 'seller', 'shop', draft, 50, NOW + 1000), '*Done.* White sneakers is now ₦30,000.');
  assert.deepEqual(f.writes[0].input, { id: 'l1', price: 30000, lastPriceIncreaseAt: new Date(NOW + 1000).toISOString() });
  assert.deepEqual(f.writes[0].condition.and[0], { stock: { eq: 3 } });
  assert.deepEqual(f.writes[0].condition.and[1], { price: { eq: 25000 } });
  const g = db(sneakers);
  assert.equal(await applyShopEdit(g.client, 'seller', 'shop', { listingId: 'l1', field: 'stock', value: 0, at: NOW }, 50, NOW), '*Done.* White sneakers: sold out.');
  assert.deepEqual(g.writes[0].input, { id: 'l1', stock: 0 });
  // Someone else's item, a late YES, and an item that moved meanwhile: nothing is written.
  const h = db(sneakers);
  assert.match(await applyShopEdit(h.client, 'other', 'shop', draft, 50, NOW), /no longer in your shop/);
  assert.match(await applyShopEdit(h.client, 'seller', 'shop', draft, 50, NOW + EDIT_CONFIRM_MS), /timed out/);
  assert.equal(h.writes.length, 0);
  const lost = { models: { Listing: { get: async () => ({ data: sneakers }) } }, graphql: async () => ({ errors: [{}] }) };
  assert.match(await applyShopEdit(lost, 'seller', 'shop', draft, 50, NOW), /changed while you were answering/);
});

test('through the business assistant: SHOP shows the menu, a change is asked then made, NO leaves it', async () => {
  const f = db(sneakers);
  const client = { ...f.client, models: { ...f.client.models,
    Storefront: { storefrontByOwner: async ({ ownerId }: any) => ({ data: ownerId === 'seller' ? [{ id: 'shop', ownerId: 'seller', handle: 'bella-fashion', name: 'Bella Fashion', status: 'LIVE' }] : [] }) },
    User: { get: async ({ id }: any) => ({ data: { id, kycTier: 'NIN', accountStatus: 'ACTIVE', completedCount: 50 } }) },
    Listing: { ...f.client.models.Listing, listingsByStorefront: async () => ({ data: [sneakers, canvas] }) } } };
  const d = { client, base: 'https://testing.cleerpayments.com', now: () => NOW };
  assert.match((await commerceTurn(commerceRequest('SHOP', null)!, 'seller', d)).text, /^\*Bella Fashion · shop menu\*/);
  const ask = await commerceTurn(commerceRequest('white sneakers sold out', null)!, 'seller', d);
  assert.equal(ask.session?.step, 'shop_edit');
  assert.deepEqual(commerceRequest('hello there', ask.session), null);
  assert.equal((await commerceTurn(commerceRequest('no', ask.session)!, 'seller', d)).text, 'OK, nothing was changed.');
  assert.equal(f.writes.length, 0);
  const done = await commerceTurn(commerceRequest('YES', ask.session)!, 'seller', d);
  assert.equal(done.text, '*Done.* White sneakers: sold out.');
  assert.equal(done.session, null);
  assert.deepEqual(f.writes[0].input, { id: 'l1', stock: 0 });
  // Not connected, or no shop: nothing is read or changed.
  assert.match((await commerceTurn(commerceRequest('white sneakers sold out', null)!, null, d)).text, /^Connect your Cleer account/);
  assert.match((await commerceTurn(commerceRequest('white sneakers sold out', null)!, 'buyer', d)).text, /^No shop is linked/);
  // Named with a seller's handle (how a seller's own number asks for buyers), or while looking at a shop: a search, never a change.
  assert.equal(commerceRequest('SHOP bella-fashion white sneakers sold out', null)?.kind, 'shop');
  assert.equal(commerceRequest('white sneakers sold out', { step: 'shop_scope', draft: { handle: 'bella-fashion' } }), null);
});
