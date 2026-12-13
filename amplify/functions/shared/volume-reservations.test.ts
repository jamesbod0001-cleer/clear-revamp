import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { updateVolume } from './volume-reservations';
import { assertWithinLimit } from './limits';
const setup = (used = 0) => {
  const db = new FakeDb();
  for (const id of ['buyer', 'seller']) db.seed('User', { id, kycTier: 'PHONE', lifetimeVolume: used });
  return { db, store: db.client().volumeStore, agreement: { id: 'a', senderId: 'buyer', recipientId: 'seller', amount: 3999.99 } };
};
test('PHONE threshold is strictly cumulative, including exact ₦50,000', async () => {
  const { db } = setup(46000);
  await assertWithinLimit(db.client(), 'buyer', 3999.99);
  await assert.rejects(assertWithinLimit(db.client(), 'buyer', 4000), /LIMIT_EXCEEDED/);
  await assert.rejects(assertWithinLimit(db.client(), 'buyer', NaN), /INVALID_AMOUNT/);
});
test('two concurrent payments reserve headroom once across both parties', async () => {
  const { db, store, agreement } = setup(46000);
  const results = await Promise.allSettled([updateVolume(agreement, 'reserve', store), updateVolume({ ...agreement, id: 'b' }, 'reserve', store)]);
  assert.equal(results.filter(r => r.status === 'fulfilled').length, 1);
  assert.equal(db.rows('VolumeLedger').length, 2);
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
  db.seed('User', { id: 'seller', lifetimeVolume: 49000 });
  await assert.rejects(updateVolume(agreement, 'reserve', store), /LIMIT_EXCEEDED/);
  assert.equal(db.rows('VolumeLedger').length, 0);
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
  await assert.rejects(assertWithinLimit(db.client(), 'buyer', 4000), /₦1,000 left\. Verify your NIN to continue\./);
  db.seed('User', { id: 'buyer', kycTier: 'NIN', lifetimeVolume: 999000 });
  await assert.rejects(assertWithinLimit(db.client(), 'buyer', 4000), (e: Error) => /Verify your business to continue\./.test(e.message) && !/NIN/.test(e.message));
  db.seed('User', { id: 'buyer', kycTier: 'BUSINESS', lifetimeVolume: 19999000 });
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
