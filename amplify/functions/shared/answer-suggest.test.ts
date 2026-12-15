import assert from 'node:assert/strict';
import test from 'node:test';
import { listingFacts, numbersFromFacts, suggestAnswer } from './answer-suggest';

const listing = { id: 'listing-0001', ownerId: 'seller-1', title: 'Bone straight wig 22 inch', description: 'Human hair, double drawn. Comes with a wig cap.',
  price: 85000, category: 'physical_goods', tag: 'New', stock: 4, deliveryMethods: ['COURIER', 'RIDER'], ownDeliveryFee: 2000, ownDeliveryDays: 2 };
const question = (over: any = {}) => ({ id: 'q-1', listingId: 'listing-0001', sellerId: 'seller-1', askerId: 'buyer-1', question: 'Does it come with a wig cap?', hidden: false, ...over });
const client = (q: any = question(), l: any = listing) => ({ models: {
  ListingQuestion: { get: async () => ({ data: q }), update: async () => { throw new Error('a draft must never be saved'); } },
  Listing: { get: async () => ({ data: l }) },
} });
const says = (answer: unknown) => async () => JSON.stringify({ answer });
const allow = async () => true;

test('the facts sent are the listing’s own, with its delivery ways in plain words', () => {
  const f = listingFacts(listing);
  assert.equal(f.priceNaira, 85000);
  assert.equal(f.inStock, 4);
  assert.deepEqual(f.delivery, ['courier delivery (price shown at checkout)', 'the shop’s own rider']);
  assert.equal(f.shopDeliveryFeeNaira, 2000);
  assert.equal(listingFacts({ ...listing, category: 'service_work' }).inStock, null);
});

test('a draft from the listing’s facts is returned and nothing is saved', async () => {
  const r = await suggestAnswer(client(), 'seller-1', { id: 'q-1' }, says('Yes, it comes with a wig cap.'), allow);
  assert.deepEqual(r, { answer: 'Yes, it comes with a wig cap.' });
});

test('no draft when the listing does not say, the model fails, or the budget is spent', async () => {
  assert.deepEqual(await suggestAnswer(client(), 'seller-1', { id: 'q-1' }, says(null), allow), { answer: null });
  assert.deepEqual(await suggestAnswer(client(), 'seller-1', { id: 'q-1' }, async () => { throw new Error('AI_BUDGET_EXCEEDED'); }, allow), { answer: null });
  assert.deepEqual(await suggestAnswer(client(), 'seller-1', { id: 'q-1' }, async () => 'not json', allow), { answer: null });
});

test('a draft with a figure the listing never gave is thrown away', async () => {
  assert.deepEqual(await suggestAnswer(client(), 'seller-1', { id: 'q-1' }, says('Yes, and it has a 6 month warranty.'), allow), { answer: null });
  assert.equal(numbersFromFacts('It is 22 inches and costs ₦85,000.', listingFacts(listing), 'How long is it?'), true);
  assert.equal(numbersFromFacts('Delivery takes 2 days for ₦2,000.', listingFacts(listing), 'How long?'), true);
  assert.equal(numbersFromFacts('It is 24 inches.', listingFacts(listing), 'How long is it?'), false);
});

test('a draft with a phone number, link or handle is thrown away', async () => {
  for (const bad of ['Call me on 08031234567.', 'See www.myshop.com for more.', 'Message me on WhatsApp.']) {
    assert.deepEqual(await suggestAnswer(client(), 'seller-1', { id: 'q-1' }, says(bad), allow), { answer: null });
  }
});

test('only the seller’s own unanswered, visible questions get a draft', async () => {
  const infer = async () => { throw new Error('the model must not be asked'); };
  await assert.rejects(suggestAnswer(client(), 'someone-else', { id: 'q-1' }, infer, allow), /NOT_FOUND/);
  await assert.rejects(suggestAnswer(client(question({ hidden: true })), 'seller-1', { id: 'q-1' }, infer, allow), /NOT_FOUND/);
  await assert.rejects(suggestAnswer(client(question({ answer: 'Yes' })), 'seller-1', { id: 'q-1' }, infer, allow), /ALREADY_ANSWERED/);
  await assert.rejects(suggestAnswer(client(question(), { ...listing, ownerId: 'other' }), 'seller-1', { id: 'q-1' }, infer, allow), /NOT_FOUND/);
  await assert.rejects(suggestAnswer(client(), 'seller-1', { id: 'q-1' }, infer, async () => false), /TOO_MANY/);
});

test('a question holding something that looks like a secret is never sent to the model', async () => {
  const infer = async () => { throw new Error('the model must not be asked'); };
  const q = question({ question: 'My card is 5399 8312 3456 7890, can I pay with it?' });
  assert.deepEqual(await suggestAnswer(client(q), 'seller-1', { id: 'q-1' }, infer, allow), { answer: null });
});
