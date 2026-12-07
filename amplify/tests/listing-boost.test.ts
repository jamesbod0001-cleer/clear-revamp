import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { boostListing, withSponsored } from '../functions/shared/listing-boost';

const db = new FakeDb();
const now = Date.parse('2026-11-26T10:00:00Z');
const store = { id: 'st', status: 'LIVE' };
const client = () => ({ ...db.client(), referralMoney: { boost: async (b: any) => {
  const u = db.table('User').get(b.ownerId)!;
  if ((u.referralBalance ?? 0) < b.amount) return false;
  db.seed('User', { ...u, referralBalance: u.referralBalance - b.amount });
  db.seed('ListingBoost', b);
  db.seed('Listing', { ...db.table('Listing').get(b.listingId), boostedUntil: b.endsAt });
  return true;
} } }) as any;

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'seller', referralBalance: 2500 });
  db.seed('Listing', { id: 'l1', ownerId: 'seller', storefrontId: 'st', active: true, stock: 3 });
});

test('a boost costs ₦2,000 from the rewards balance and lasts 7 days', async () => {
  const r = await boostListing(client(), 'seller', store, 'l1', now);
  assert.equal(r.boostedUntil, '2026-12-03T10:00:00.000Z');
  assert.equal(db.table('User').get('seller')!.referralBalance, 500);
  await assert.rejects(boostListing(client(), 'seller', store, 'l1', now + 1000), /ALREADY_BOOSTED/);
});

test('no boost without enough balance, on someone else’s or a sold-out product, or from a paused shop', async () => {
  db.seed('User', { id: 'seller', referralBalance: 1999 });
  await assert.rejects(boostListing(client(), 'seller', store, 'l1', now), /NOT_ENOUGH_BALANCE/);
  db.seed('User', { id: 'seller', referralBalance: 5000 });
  await assert.rejects(boostListing(client(), 'other', store, 'l1', now), /NOT_FOUND/);
  db.seed('Listing', { id: 'l1', ownerId: 'seller', storefrontId: 'st', active: true, stock: 0 });
  await assert.rejects(boostListing(client(), 'seller', store, 'l1', now), /UNAVAILABLE/);
  await assert.rejects(boostListing(client(), 'seller', { id: 'st', status: 'PAUSED' }, 'l1', now), /UNAVAILABLE/);
  assert.equal(db.table('User').get('seller')!.referralBalance, 5000, 'nothing is charged when a boost is refused');
});

test('sponsored results go first, at most two, and expired boosts rank normally', () => {
  const until = '2026-12-01T00:00:00Z', past = '2026-11-01T00:00:00Z';
  const rows = [{ h: 'a' }, { h: 'b', boostedUntil: until }, { h: 'c', boostedUntil: past }, { h: 'd', boostedUntil: until }, { h: 'e', boostedUntil: until }];
  assert.deepEqual(withSponsored(rows, now).map(r => [r.h, r.sponsored]), [['b', true], ['d', true], ['a', false], ['c', false], ['e', false]]);
});
