import test from 'node:test';
import assert from 'node:assert/strict';
import { sellerOrderRequest, transactionMenuRequest } from './seller-text';

test('seller language starts an agreed sale, not a marketplace search', () => {
  for (const text of ['I just sold shoes for 35k', 'I don sell dress for 20k', 'Customer bought a phone', 'New order: bag for 15k', 'Create payment link for shoes', 'I sold']) assert.equal(sellerOrderRequest(text), true, text);
  for (const text of ['I need shoes', 'find shoes under 35k', 'I have not sold anything', 'refund buyer', 'hello', 'I sold shoes ' + 'x'.repeat(650)]) {
    assert.equal(sellerOrderRequest(text), false, text);
  }
});
test('read-only intent shortcuts do not approve money movement', () => {
  assert.equal(transactionMenuRequest('Buyer don pay?'), 'wa_deals');
  assert.equal(transactionMenuRequest('Where is my order?'), 'wa_deals');
  assert.equal(transactionMenuRequest('My receipts'), 'wa_pick:receipt');
  assert.equal(transactionMenuRequest('I want to pay'), 'wa_pick:pay');
  for (const text of ['release money', 'refund my order', 'cancel my deal', 'show another seller’s orders']) assert.equal(transactionMenuRequest(text), undefined);
});
