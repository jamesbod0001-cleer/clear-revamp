import test from 'node:test';
import assert from 'node:assert/strict';
import { shopFindability } from './shop-findability';

const store = { status: 'LIVE', city: 'Ikeja', geoCell: '26:13' };
const owner = { kycTier: 'NIN', accountStatus: 'ACTIVE', lostDisputes: 0 };
const listings = [{ active: true, stock: 3 }];

test('a healthy shop can be found', () => {
  assert.deepEqual(shopFindability(store, owner, listings, true), { findable: true, issues: [] });
  assert.deepEqual(shopFindability({ ...store, geoCell: null }, owner, [{ active: true, stock: null }], true).issues, [], 'a city alone is enough');
});

test('each thing that hides a shop is named on its own', () => {
  const issues = (s: any = store, o: any = owner, l: any[] = listings, bank = true) => shopFindability(s, o, l, bank).issues;
  assert.deepEqual(issues({ ...store, status: 'PAUSED' }), ['PAUSED']);
  assert.deepEqual(issues(store, { ...owner, kycTier: 'NONE' }), ['NOT_VERIFIED']);
  assert.deepEqual(issues(store, owner, listings, false), ['NO_BANK']);
  assert.deepEqual(issues(store, { ...owner, lostDisputes: 1 }), ['LOST_DISPUTE']);
  assert.deepEqual(issues(store, { ...owner, privacyStorefrontSearch: false }), ['SEARCH_OFF']);
  assert.deepEqual(issues({ status: 'LIVE', city: ' ', geoCell: null }), ['NO_AREA']);
  assert.deepEqual(issues(store, owner, []), ['NO_PRODUCT']);
  assert.deepEqual(issues(store, owner, [{ active: true, stock: 0 }, { active: false, stock: 4 }]), ['NO_PRODUCT']);
  assert.deepEqual(issues({ status: 'PAUSED', city: null, geoCell: null }, null, [], false), ['PAUSED', 'NOT_VERIFIED', 'NO_BANK', 'NO_AREA', 'NO_PRODUCT']);
});
