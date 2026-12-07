import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { askQuestion, answerQuestion, hideQuestion, publicQuestions, sellerQuestions, contactRefusal } from '../functions/shared/listing-questions';

const db = new FakeDb();
const client = db.client() as any;
const now = '2026-11-26T10:00:00.000Z';
const allow = async () => true;

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', firstName: 'Adaeze', lastName: 'Okafor' });
  db.seed('Storefront', { id: 'st', ownerId: 'seller', handle: 'tunde', status: 'LIVE' });
  db.seed('Listing', { id: 'listing-0001', storefrontId: 'st', ownerId: 'seller', title: 'iPhone 13', active: true });
});

test('a buyer asks, the seller answers, and only the answer and first name go public', async () => {
  const { id } = await askQuestion(client, 'buyer', { listingId: 'listing-0001', question: 'Is the battery health above 85%?' }, now, allow);
  assert.deepEqual(await publicQuestions(client, 'listing-0001'), [], 'unanswered questions are not public');
  await answerQuestion(client, 'seller', { id, answer: 'Yes, 89%.' }, now);
  const shown = await publicQuestions(client, 'listing-0001');
  assert.deepEqual(shown, [{ question: 'Is the battery health above 85%?', answer: 'Yes, 89%.', answeredAt: now, askedBy: 'Adaeze' }]);
  assert.equal(JSON.stringify(shown).includes('Okafor'), false);
  assert.ok(db.rows('Activity').some(a => a.userId === 'buyer' && a.entityId === 'storefront:tunde'), 'the asker is told, and the alert opens the shop');
});

test('contact details are refused in questions and answers', async () => {
  for (const text of ['call me on 0803 555 1234', 'whatsapp me', 'email ada@example.com', 'see www.myshop.com', 'dm @tunde_gadgets']) {
    assert.equal(contactRefusal(text), 'CONTACT_NOT_ALLOWED', text);
  }
  assert.equal(contactRefusal('Is it the 256GB model with 2 SIM slots?'), null);
  await assert.rejects(askQuestion(client, 'buyer', { listingId: 'listing-0001', question: 'Call me on 08035551234' }, now, allow), /CONTACT_NOT_ALLOWED/);
});

test('sellers cannot ask on their own listing, strangers cannot answer, and hidden questions disappear', async () => {
  await assert.rejects(askQuestion(client, 'seller', { listingId: 'listing-0001', question: 'Is this real?' }, now, allow), /OWN_LISTING/);
  const { id } = await askQuestion(client, 'buyer', { listingId: 'listing-0001', question: 'Does it come with a charger?' }, now, allow);
  await assert.rejects(answerQuestion(client, 'buyer', { id, answer: 'Yes' }, now), /NOT_FOUND/);
  await answerQuestion(client, 'seller', { id, answer: 'Yes, original.' }, now);
  await hideQuestion(client, 'seller', { id });
  assert.deepEqual(await publicQuestions(client, 'listing-0001'), []);
  assert.deepEqual(await sellerQuestions(client, 'seller'), []);
});

test('asking is limited per listing and per day', async () => {
  for (let i = 0; i < 3; i++) await askQuestion(client, 'buyer', { listingId: 'listing-0001', question: `Question number ${i}?` }, now, allow);
  await assert.rejects(askQuestion(client, 'buyer', { listingId: 'listing-0001', question: 'One more?' }, now, allow), /TOO_MANY_OPEN/);
  db.tables.delete('ListingQuestion');
  await assert.rejects(askQuestion(client, 'buyer', { listingId: 'listing-0001', question: 'Any more stock?' }, now, async () => false), /TOO_MANY/);
});

test('answered questions on an appointment listing are public too', async () => {
  const bookingId = `BOOKING-${'a1'.repeat(32)}`;
  db.seed('Listing', { id: bookingId, storefrontId: 'st', ownerId: 'seller', title: 'Braiding, 2pm', active: true });
  const { id } = await askQuestion(client, 'buyer', { listingId: bookingId, question: 'Do you bring the extensions?' }, now, allow);
  await answerQuestion(client, 'seller', { id, answer: 'Yes, they are included.' }, now);
  assert.deepEqual((await publicQuestions(client, bookingId)).map(q => q.answer), ['Yes, they are included.']);
});
