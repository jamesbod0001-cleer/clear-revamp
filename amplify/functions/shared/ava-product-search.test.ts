import assert from 'node:assert/strict';
import test from 'node:test';
import { avaProductSearch, findAction } from './ava-product-search';

const seller = { name: 'Kemi Phones', handle: 'kemi-phones', city: 'Ikeja', product: 'iPhone 13 128GB', listingId: 'listing-0001', price: 450000, salePrice: 430000,
  match: 'exact', delivery: ['COURIER', 'RIDER'], pickup: true, ownDeliveryFee: 2000 };
const allow = async () => true;

test('Ava gets the items with price, shop and ways to get them, and the chat gets a Find button', async () => {
  const asked: any[] = [];
  const r = await avaProductSearch({}, 'user-1', { item: ' iPhone 13 ', area: 'Ikeja' }, async p => { asked.push(p); return { sellers: [seller, { shop: { handle: 'x' } }] }; }, allow);
  assert.deepEqual(asked, [{ product: 'iPhone 13', city: 'Ikeja' }]);
  assert.equal(r.action, 'find:iPhone%2013:Ikeja');
  const body = JSON.parse(r.text);
  assert.equal(body.items.length, 1);
  assert.deepEqual(body.items[0], { item: 'iPhone 13 128GB', priceNaira: 430000, shop: 'Kemi Phones', area: 'Ikeja', sameThing: true,
    waysToGetIt: ['courier, price shown at checkout', 'the shop’s own rider', 'pick up from the shop'], shopRiderFeeNaira: 2000 });
  assert.ok(!r.text.includes('listing-0001') && !r.text.includes('kemi-phones'), 'no ids or links for the model to repeat');
});

test('nothing found still offers the Find button, and says no shop lists it', async () => {
  const r = await avaProductSearch({}, 'user-1', { item: 'ps5', area: 'Ikeja' }, async () => ({ sellers: [] }), allow);
  assert.equal(r.action, findAction('ps5', 'Ikeja'));
  assert.deepEqual(JSON.parse(r.text).items, []);
});

test('no item or no area asks for it without searching; a limit or failure is said plainly', async () => {
  const never = async () => { throw new Error('must not search'); };
  assert.match((await avaProductSearch({}, 'u', { item: '', area: 'Ikeja' }, never, allow)).text, /what they are looking for/);
  assert.match((await avaProductSearch({}, 'u', { item: 'wig' }, never, allow)).text, /which area or city/);
  assert.match((await avaProductSearch({}, 'u', { item: 'wig', area: 'Lekki' }, never, async () => false)).text, /Too many searches/);
  const failed = await avaProductSearch({}, 'u', { item: 'wig', area: 'Lekki' }, async () => { throw new Error('SEARCH_UNAVAILABLE|x'); }, allow);
  assert.match(failed.text, /could not run/);
  assert.equal(failed.action, undefined);
});

test('courier prices at checkout are mentioned only when an item can go by courier', async () => {
  const note = async (delivery: string[]) =>
    JSON.parse((await avaProductSearch({}, 'u', { item: 'iPhone 13', area: 'Ikeja' }, async () => ({ sellers: [{ ...seller, delivery }] }), allow)).text).note as string;
  assert.match(await note(['COURIER', 'MEETUP']), /Courier prices are shown at checkout/);
  const meetUpOnly = await note(['MEETUP']);
  assert.doesNotMatch(meetUpOnly, /checkout/);
  assert.match(meetUpOnly, /only the ways listed/i);
});
