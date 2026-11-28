import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

// Guards the read rules that keep personal and bank data private. These are schema declarations, so a source
// check is the only offline test; the testing deploy confirms them against AppSync.
const model = (name: string) => readFileSync(new URL(`../data/models/${name}.ts`, import.meta.url), 'utf8');
const line = (src: string, field: string) => src.split('\n').find(l => l.trimStart().startsWith(`${field}:`)) ?? '';

test('only the paid seller can read the full account number on a deal', () => {
  const rule = line(model('agreement'), 'recipientAccountNumber');
  assert.match(rule, /ownerDefinedIn\('recipientId'\)/);
  assert.doesNotMatch(rule, /participants|required\(\)/);
});

test('payout accounts, payment links and status history are never public', () => {
  assert.doesNotMatch(model('payout-destination'), /allow\.(authenticated|guest|publicApiKey)\(/);
  assert.doesNotMatch(model('payment-link'), /allow\.(guest|publicApiKey)\(/);
  assert.doesNotMatch(model('status-history'), /allow\.(authenticated|guest|publicApiKey)\(/);
});

test('a shop’s location and visit count stay with its owner', () => {
  const store = model('storefront');
  for (const field of ['nearbyLatitude', 'nearbyLongitude', 'badgeVisits']) {
    assert.match(line(store, field), /ownerDefinedIn\('ownerId'\)/, field);
  }
});

test('listing questions are readable only by the seller and the asker', () => {
  const src = model('storefront');
  const block = src.slice(src.indexOf('export const ListingQuestion'));
  assert.doesNotMatch(block, /allow\.(authenticated|guest|publicApiKey)\(/);
});

test('shop staff records are readable only by the owner and the staff member', () => {
  const src = model('storefront');
  const block = src.slice(src.indexOf('export const StoreStaff'));
  assert.doesNotMatch(block, /allow\.(authenticated|guest|publicApiKey)\(/);
});
