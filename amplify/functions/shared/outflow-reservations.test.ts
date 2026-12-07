import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { reserveOutflow, moneyKobo } from './outflow-reservations';
const past = new Date(Date.now() - 10000).toISOString();
function setup() {
  const db = new FakeDb();
  db.seed('Agreement', { id: 'a', status: 'PROCESSING_RELEASE', statusReason: 'SPLIT:50', currency: 'NGN', amount: 1000, releaseEligibleAt: past });
  return { db, client: db.client() };
}
const row = (id: string, amount: number) => ({ id, agreementId: 'a', currency: 'NGN', amount, status: 'PENDING' });
test('competing payout and refund cannot reserve more than the verified collection', async () => {
  const { db, client } = setup();
  const results = await Promise.allSettled([reserveOutflow(client, 'Payout', row('p', 700), 1000), reserveOutflow(client, 'Refund', row('r', 600), 1000)]);
  assert.equal(results.filter(r => r.status === 'fulfilled').length, 1);
  const total = [...db.rows('Payout'), ...db.rows('Refund')].reduce((n, r) => n + r.amount, 0);
  assert.ok(total <= 1000);
  assert.equal(db.rows('Agreement')[0].settlementRevision, 1);
});
test('legacy pending reservations count even without a prior agreement revision', async () => {
  const { db, client } = setup();
  db.seed('Payout', row('old-payout', 600));
  db.seed('Refund', row('old-refund', 300));
  await assert.rejects(reserveOutflow(client, 'Refund', row('new-refund', 200), 1000), /EXCEEDS/);
  assert.equal(db.rows('Refund').length, 1);
});
test('a cancellation winning the claim race prevents a payout reservation', async () => {
  const { db, client } = setup();
  const commit = client.outflowStore.commit;
  client.outflowStore.commit = async (...args: Parameters<typeof commit>) => {
    db.seed('Agreement', { ...db.rows('Agreement')[0], status: 'CANCELLED' });
    return commit(...args);
  };
  await assert.rejects(reserveOutflow(client, 'Payout', row('p', 500), 1000), /STATE_CHANGED/);
  assert.equal(db.rows('Payout').length, 0);
});
test('concurrent retries claim a movement once and leave no orphan revision', async () => {
  const { db, client } = setup();
  const results = await Promise.all([reserveOutflow(client, 'Payout', row('p', 500), 1000), reserveOutflow(client, 'Payout', row('p', 500), 1000)]);
  assert.equal(results.filter(r => r.data).length, 1);
  assert.equal(db.rows('Payout').length, 1); assert.equal(db.rows('Agreement')[0].settlementRevision, 1);
});
test('money reservations reject invalid precision, nonfinite amounts and premature release', async () => {
  for (const value of [NaN, Infinity, -1, 0.001]) assert.throws(() => moneyKobo(value), /Invalid money/);
  const { db, client } = setup();
  db.seed('Agreement', { ...db.rows('Agreement')[0], releaseEligibleAt: new Date(Date.now() + 60000).toISOString() });
  await assert.rejects(reserveOutflow(client, 'Payout', row('p', 500), 1000), /STATE_CHANGED/);
});

test('a failed atomic commit cannot leave a payment row behind', async () => {
  const { db, client } = setup();
  client.outflowStore.commit = async () => { throw new Error('Storage unavailable'); };
  await assert.rejects(reserveOutflow(client, 'Payout', row('p', 500), 1000), /Storage unavailable/);
  assert.equal(db.rows('Payout').length, 0); assert.equal(db.rows('Agreement')[0].settlementRevision, undefined);
});

test('a seller frozen between checks and claim cannot acquire an outflow reservation', async () => {
  const { db, client } = setup();
  db.seed('Agreement', { ...db.rows('Agreement')[0], recipientId: 'seller' });
  db.seed('User', { id: 'seller', accountStatus: 'ACTIVE' });
  const commit = client.outflowStore.commit;
  client.outflowStore.commit = async (...args: Parameters<typeof commit>) => {
    db.seed('User', { id: 'seller', accountStatus: 'FROZEN' });
    return commit(...args);
  };
  await assert.rejects(reserveOutflow(client, 'Payout', row('p', 500), 1000), /conflicted/);
  assert.equal(db.rows('Payout').length, 0);
});

test('an agreement release hold refuses payout even after PROCESSING_RELEASE', async () => {
  const {db,client}=setup();
  db.table('Agreement').get('a')!.autoReleaseBlocked=true;
  await assert.rejects(reserveOutflow(client,'Payout',row('held',500),1000),/PAYOUT_STATE_CHANGED/);
  assert.equal(db.rows('Payout').length,0);
});
