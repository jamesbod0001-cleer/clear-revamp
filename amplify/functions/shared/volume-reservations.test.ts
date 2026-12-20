import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { updateVolume } from './volume-reservations';
import { assertWithinLimit, dayRowId, lagosDay } from './limits';
const TODAY = lagosDay();
/** What someone has already used of a day's allowance: one ledger row per person per day (limits.ts). */
const usedToday = (db: FakeDb, id: string, amount: number, day = TODAY) =>
  db.seed('VolumeLedger', { id: dayRowId(id, day), userId: id, agreementId: `DAY#${day}`, amount, status: 'COUNTED' });
const today = (db: FakeDb, id: string) => db.table('VolumeLedger').get(dayRowId(id))?.amount ?? 0;
const holds = (db: FakeDb) => db.rows('VolumeLedger').filter(r => !String(r.id).startsWith('DAY#'));
const setup = (used = 0) => {
  const db = new FakeDb();
  for (const id of ['buyer', 'seller']) { db.seed('User', { id, kycTier: 'PHONE', lifetimeVolume: used }); if (used) usedToday(db, id, used); }
  return { db, store: db.client().volumeStore, agreement: { id: 'a', senderId: 'buyer', recipientId: 'seller', amount: 3999.99 } };
};
test('PHONE threshold is strictly cumulative over the day, including exact ₦50,000', async () => {
  const { db } = setup(46000);
  await assertWithinLimit(db.client(), 'buyer', 3999.99);
  await assert.rejects(assertWithinLimit(db.client(), 'buyer', 4000), /LIMIT_EXCEEDED/);
  await assert.rejects(assertWithinLimit(db.client(), 'buyer', NaN), /INVALID_AMOUNT/);
});
test('two concurrent payments reserve headroom once across both parties', async () => {
  const { db, store, agreement } = setup(46000);
  const results = await Promise.allSettled([updateVolume(agreement, 'reserve', store), updateVolume({ ...agreement, id: 'b' }, 'reserve', store)]);
  assert.equal(results.filter(r => r.status === 'fulfilled').length, 1);
  assert.equal(holds(db).length, 2);
  assert.equal(db.table('User').get('buyer')!.reservedVolume, 3999.99);
});
test('retries reuse holds and count funded volume exactly once', async () => {
  const { db, store, agreement } = setup(46000);
  await updateVolume(agreement, 'reserve', store);
  await updateVolume(agreement, 'reserve', store);
  await updateVolume(agreement, 'count', store);
  await updateVolume(agreement, 'count', store);
  await updateVolume(agreement, 'release', store);
  assert.equal(db.table('User').get('buyer')!.lifetimeVolume, 49999.99);
  assert.equal(db.table('User').get('buyer')!.reservedVolume, 0);
});
test('cancelled unpaid reservations free headroom without reducing successful lifetime volume', async () => {
  const { db, store, agreement } = setup(46000);
  await updateVolume(agreement, 'reserve', store);
  await updateVolume(agreement, 'release', store);
  await updateVolume(agreement, 'release', store);
  assert.equal(db.table('User').get('buyer')!.lifetimeVolume, 46000);
  assert.equal(db.table('User').get('buyer')!.reservedVolume, 0);
  await updateVolume({ ...agreement, id: 'b' }, 'reserve', store);
});
test('seller limit rejection cannot leave a buyer reservation', async () => {
  const { db, store, agreement } = setup();
  db.seed('User', { id: 'seller', lifetimeVolume: 49000 }); usedToday(db, 'seller', 49000);
  await assert.rejects(updateVolume(agreement, 'reserve', store), /LIMIT_EXCEEDED/);
  assert.equal(holds(db).length, 0);
  assert.equal(today(db, 'buyer'), 0);
});
test('legacy ledger rows remain counted and verified accounts allow their exact higher cap', async () => {
  const { db, store, agreement } = setup(46000);
  for (const id of ['buyer', 'seller']) db.seed('VolumeLedger', { id: `a#${id}`, amount: agreement.amount });
  await updateVolume(agreement, 'count', store);
  assert.equal(db.table('User').get('buyer')!.lifetimeVolume, 46000);
  db.seed('User', { id: 'buyer', kycTier: 'NIN', lifetimeVolume: 996000 });
  await assertWithinLimit(db.client(), 'buyer', 4000);
});
test('the limit message names the next step for the account’s own tier', async () => {
  const { db } = setup(49000);
  await assert.rejects(assertWithinLimit(db.client(), 'buyer', 4000), /₦1,000 left today\. Verify your NIN to continue\./);
  db.seed('User', { id: 'buyer', kycTier: 'NIN', lifetimeVolume: 999000 });
  await assert.rejects(assertWithinLimit(db.client(), 'buyer', 4000), (e: Error) => /₦50,000 a day/.test(e.message) && /Add your BVN to raise it/.test(e.message) && !/NIN/.test(e.message));
  db.seed('User', { id: 'buyer', kycTier: 'BUSINESS', lifetimeVolume: 19999000 }); usedToday(db, 'buyer', 19999000);
  await assert.rejects(assertWithinLimit(db.client(), 'buyer', 4000), (e: Error) => /Contact Cleer Support to continue\./.test(e.message) && !/Verify/.test(e.message));
});

test('a pay code admits only one of two payments that together exceed its buyer cap', async () => {
  const { store, agreement } = setup();
  const first = { ...agreement, paymentLinkId: 'link' };
  const second = { ...first, id: 'b' };
  const outcomes = await Promise.allSettled([updateVolume(first, 'reserve', store, 5000), updateVolume(second, 'reserve', store, 5000)]);
  assert.equal(outcomes.filter(outcome => outcome.status === 'fulfilled').length, 1);
  const [accepted, blocked] = outcomes[0].status === 'fulfilled' ? [first, second] : [second, first];
  await updateVolume(accepted, 'release', store);
  await updateVolume(blocked, 'reserve', store, 5000);
  await updateVolume(blocked, 'count', store);
  await assert.rejects(updateVolume({ ...first, id: 'c' }, 'reserve', store, 5000), /PAY_CODE_LIMIT/);
});

test('the limit is a day’s, not a lifetime’s: yesterday’s deals leave today’s allowance whole', async () => {
  const db = new FakeDb(), yesterday = lagosDay(Date.now() - 86_400_000);
  for (const id of ['buyer', 'seller']) { db.seed('User', { id, kycTier: 'NIN', lifetimeVolume: 900_000 }); usedToday(db, id, 50_000, yesterday); }
  const store = db.client().volumeStore, deal = { id: 'a', senderId: 'buyer', recipientId: 'seller', amount: 50_000 };
  await updateVolume(deal, 'reserve', store);
  assert.equal(today(db, 'buyer'), 50_000);
  assert.equal(db.table('VolumeLedger').get(dayRowId('buyer', yesterday))!.amount, 50_000);
  await assert.rejects(updateVolume({ ...deal, id: 'b', amount: 1500 }, 'reserve', store), /₦50,000 a day and has ₦0 left today/);
  // A hold given up the same day gives the allowance back; one that is funded does not.
  await updateVolume(deal, 'release', store);
  assert.equal(today(db, 'buyer'), 0);
  await updateVolume({ ...deal, id: 'c' }, 'reserve', store);
  await updateVolume({ ...deal, id: 'c' }, 'count', store);
  await updateVolume({ ...deal, id: 'c' }, 'release', store);
  assert.equal(today(db, 'buyer'), 50_000);
  assert.equal(db.table('User').get('buyer')!.lifetimeVolume, 950_000);
});
test('with NIN and BVN both verified the day’s allowance is ₦200,000', async () => {
  const db = new FakeDb();
  for (const id of ['buyer', 'seller']) db.seed('User', { id, kycTier: 'NIN', secondIdAt: '2026-12-01T00:00:00.000Z' });
  const store = db.client().volumeStore;
  await updateVolume({ id: 'a', senderId: 'buyer', recipientId: 'seller', amount: 200_000 }, 'reserve', store);
  await assert.rejects(updateVolume({ id: 'b', senderId: 'buyer', recipientId: 'seller', amount: 1500 }, 'reserve', store), /₦200,000 a day/);
});

test('many buyers paying one seller at the same moment: every hold lands once and the seller’s day adds up exactly', async () => {
  const db = new FakeDb();
  db.seed('User', { id: 'shop', kycTier: 'BUSINESS' });
  const buyers = Array.from({ length: 12 }, (_, i) => `b${i}`);
  for (const id of buyers) db.seed('User', { id, kycTier: 'NIN' });
  const store = db.client().volumeStore;
  const results = await Promise.allSettled(buyers.map(id => updateVolume({ id: `deal-${id}`, senderId: id, recipientId: 'shop', amount: 10_000 }, 'reserve', store)));
  const landed = results.filter(r => r.status === 'fulfilled').length;
  // Nobody is charged against the allowance without a hold, and no hold is missing from it.
  assert.equal(today(db, 'shop'), landed * 10_000);
  assert.equal(db.table('User').get('shop')!.reservedVolume, landed * 10_000);
  assert.equal(holds(db).filter(r => r.userId === 'shop').length, landed);
  for (const r of results) if (r.status === 'rejected') assert.match(String(r.reason), /ACCOUNT_LIMIT_BUSY/);
  assert.ok(landed >= 8, `most of 12 simultaneous payments get through (${landed})`);
});
