import test from 'node:test';
import assert from 'node:assert/strict';
import { firstNameOf, hasRoleWord, nameRoles, namedActivityText } from './activity-names';

test('a seller reads the buyer by name, a buyer reads the seller by name', () => {
  assert.equal(nameRoles('The sender has accepted your request and will make payment.', 'seller', 'Ola'), 'Ola has accepted your request and will make payment.');
  assert.equal(nameRoles('Waiting for the buyer to confirm receipt of the item.', 'seller', 'Ola'), 'Waiting for Ola to confirm receipt of the item.');
  assert.equal(nameRoles('once the buyer’s time to report a problem has passed.', 'seller', 'Ola'), 'once Ola’s time to report a problem has passed.');
  assert.equal(nameRoles('The seller added a courier tracking number.', 'buyer', 'Adeola'), 'Adeola added a courier tracking number.');
  assert.equal(nameRoles('The provider has finished Stage 1.', 'buyer', 'Adeola'), 'Adeola has finished Stage 1.');
  assert.equal(nameRoles('The other side cancelled before any work started.', 'buyer', 'Adeola'), 'Adeola cancelled before any work started.');
});

test('nothing changes without a name, for the reader’s own role, or for "a buyer"', () => {
  assert.equal(nameRoles('The buyer added where it goes.', 'seller', null), 'The buyer added where it goes.');
  assert.equal(nameRoles('The buyer added where it goes.', 'seller', '  '), 'The buyer added where it goes.');
  assert.equal(nameRoles('Take it back to the seller.', 'seller', 'Ola'), 'Take it back to the seller.');
  assert.equal(nameRoles('A buyer paid for an item you no longer had.', 'seller', 'Ola'), 'A buyer paid for an item you no longer had.');
  assert.equal(hasRoleWord('You cancelled this payment request.'), false);
  assert.equal(hasRoleWord('The buyer can pay after you accept.'), true);
  assert.equal(hasRoleWord('The buyer can pay after you accept.'), true, 'asking twice gives the same answer');
});

test('first names: legal name first, capital letter, never the sign-up placeholder', () => {
  assert.equal(firstNameOf({ firstName: 'ola', lastName: 'ola' } as any), 'Ola');
  assert.equal(firstNameOf({ firstName: 'Ade', legalFirstName: 'Adeola' }), 'Adeola');
  assert.equal(firstNameOf({ firstName: 'Pending' }), null);
  assert.equal(firstNameOf(null), null);
});

test('the saved text names the other person, and any gap leaves it as written', async () => {
  const deal = { id: 'deal', senderId: 'buyer', recipientId: 'seller' };
  const users: Record<string, any> = { buyer: { firstName: 'ola' }, seller: { firstName: 'Adeola' } };
  const client = { models: { Agreement: { get: async ({ id }: any) => ({ data: id === 'deal' ? deal : null }) }, User: { get: async ({ id }: any) => ({ data: users[id] ?? null }) } } };
  assert.equal(await namedActivityText(client, 'seller', 'deal', 'The sender has accepted your request.'), 'Ola has accepted your request.');
  assert.equal(await namedActivityText(client, 'buyer', 'deal', 'The other side cancelled.'), 'Adeola cancelled.');
  assert.equal(await namedActivityText(client, 'rider', 'deal', 'The buyer is waiting.'), 'The buyer is waiting.', 'not a party to the deal');
  assert.equal(await namedActivityText(client, 'seller', 'listing-1', 'The buyer is waiting.'), 'The buyer is waiting.', 'not a deal');
  assert.equal(await namedActivityText({ models: {} }, 'seller', 'deal', 'The buyer is waiting.'), 'The buyer is waiting.', 'no access');
  const broken = { models: { Agreement: { get: async () => { throw new Error('down'); } }, User: { get: async () => ({ data: null }) } } };
  assert.equal(await namedActivityText(broken, 'seller', 'deal', 'The buyer is waiting.'), 'The buyer is waiting.', 'a failed read');
});
