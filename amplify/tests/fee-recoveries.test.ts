import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { applyFeeRecoveries } from '../functions/shared/cancel';

const db = new FakeDb();
beforeEach(() => db.tables.clear());
const debt = (id = 'fee', amount = 100) => db.seed('FeeRecovery', { id, sellerId: 'seller', amount, status: 'OPEN' });
const recover = (key: string, amount = 1000, client: any = db.client()) => applyFeeRecoveries(client, 'seller', 'agreement', amount, key);

test('a debt belongs to one milestone, and its retry keeps the same deduction', async () => {
  debt();
  assert.equal((await recover('MILESTONE:one')).deduct, 100);
  assert.equal((await recover('MILESTONE:two')).deduct, 0);
  assert.equal((await recover('MILESTONE:one')).deduct, 100);
});

test('two payouts racing on an OPEN index snapshot cannot both recover the same debt', async () => {
  debt();
  const client: any = db.client();
  // Both invocations read the same stale OPEN row, regardless of when their claim executes.
  const snapshot = { ...db.rows('FeeRecovery')[0] };
  const model = client.models.FeeRecovery;
  model.feeRecoveriesBySeller = async () => ({ data: [snapshot] });
  const racing = { ...client, models: { FeeRecovery: model } };
  const results = await Promise.all([recover('MILESTONE:one', 1000, racing), recover('MILESTONE:two', 1000, racing)]);
  assert.equal(results.reduce((sum, r) => sum + r.deduct, 0), 100);
});

test('a stale index on a retry still uses its existing claim', async () => {
  debt();
  const snapshot = { ...db.rows('FeeRecovery')[0] };
  await recover('MILESTONE:one');
  const client: any = db.client();
  const model = client.models.FeeRecovery;
  model.feeRecoveriesBySeller = async () => ({ data: [snapshot] });
  assert.equal((await recover('MILESTONE:one', 1000, { ...client, models: { FeeRecovery: model } })).deduct, 100);
});

test('legacy recovered rows are never charged again without a payout identity', async () => {
  db.seed('FeeRecovery', { ...debt(), status: 'RECOVERED', recoveredOnAgreementId: 'agreement' });
  assert.equal((await recover('MILESTONE:one')).deduct, 0);
});

test('a large debt does not hide smaller recoveries, and every page is read', async () => {
  debt('large', 5000); debt('small', 50);
  const client: any = db.client();
  const model = client.models.FeeRecovery;
  model.feeRecoveriesBySeller = async (_keys: unknown, options: any) => options.nextToken
    ? { data: [db.table('FeeRecovery').get('small')], nextToken: null }
    : { data: [db.table('FeeRecovery').get('large')], nextToken: 'page2' };
  const r = await recover('MILESTONE:one', 1000, { ...client, models: { FeeRecovery: model } });
  assert.deepEqual(r, { deduct: 50, ids: ['small'] });
  assert.equal(db.table('FeeRecovery').get('large')!.status, 'OPEN');
});

test('unknown claim errors block the payout instead of silently omitting a deduction', async () => {
  debt();
  const client = { ...db.client(), graphql: async () => ({ errors: [{ message: 'not authorized' }] }) };
  await assert.rejects(recover('MILESTONE:one', 1000, client), /could not be confirmed/);
});
