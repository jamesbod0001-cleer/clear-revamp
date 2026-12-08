import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { applyFeeRecoveries } from '../functions/shared/cancel';

const db = new FakeDb();
beforeEach(() => db.tables.clear());
const debt = (id = 'fee', amount = 100) => db.seed('FeeRecovery', { id, sellerId: 'seller', amount, status: 'OPEN' });
const recover = (key: string, amount = 1000, client: any = db.client()) => applyFeeRecoveries(client, 'seller', 'agreement', amount, key);

const claimed = (id = 'fee', amount = 100, on = 'MILESTONE:one') => db.seed('FeeRecovery', { id, sellerId: 'seller', amount, status: 'RECOVERED', recoveredOnAgreementId: 'agreement', recoveredOnPayoutId: on });
const stillOpen = () => db.rows('FeeRecovery').filter((r: any) => r.status === 'OPEN');

/** A courier's extra charge staff put on the seller. `recover` pays out the deal called 'agreement'. */
const DCH = 'DCH-s1-REWEIGH-WB-1001';
const charge = (id = DCH, amount = 100, agreementId = 'agreement') => db.seed('FeeRecovery', { id, sellerId: 'seller', sellerIds: ['seller'], agreementId, amount, reason: 'DELIVERY_REWEIGH', status: 'OPEN' });

// No debts (owner, 8 Dec 2026): nothing owed from an earlier deal is taken from a payout. The one open row still taken
// is a courier's extra charge on the deal being paid out (`DCH-…` with this deal's id), from that deal's own payout.

test('a courier charge on this deal is taken from this deal’s payout by one payout only, and its retry keeps the same deduction', async () => {
  charge();
  assert.deepEqual(await recover('MILESTONE:one'), { deduct: 100, ids: [DCH] });
  assert.deepEqual(await recover('MILESTONE:two'), { deduct: 0, ids: [] });
  assert.deepEqual(await recover('MILESTONE:one'), { deduct: 100, ids: [DCH] });
  const row = db.table('FeeRecovery').get(DCH)!;
  assert.deepEqual([row.status, row.amount, row.recoveredOnAgreementId, row.recoveredOnPayoutId], ['RECOVERED', 100, 'agreement', 'MILESTONE:one']);
  assert.equal(db.rows('FeeRecovery').length, 1);
});

test('a courier charge on a different deal, and other kinds of open row on this deal, are left open', async () => {
  charge('DCH-s9-REWEIGH-WB-2002', 100, 'another-deal');
  db.seed('FeeRecovery', { id: 'FEE-agreement', sellerId: 'seller', agreementId: 'agreement', amount: 100, reason: 'SELLER_CANCEL', status: 'OPEN' });
  db.seed('FeeRecovery', { id: 'DLV-s1', sellerId: 'seller', agreementId: 'agreement', amount: 100, reason: 'DELIVERY', status: 'OPEN' });
  db.seed('FeeRecovery', { id: 'DCB-another-deal', sellerId: 'seller', agreementId: 'another-deal', amount: 100, reason: 'DELIVERY_CHARGE_BUYER', status: 'OPEN' });
  db.seed('FeeRecovery', { id: 'FEE-another-deal', sellerId: 'seller', agreementId: 'another-deal', amount: 100, reason: 'SELLER_DECLINED', status: 'OPEN' });
  assert.deepEqual(await recover('AGREEMENT:agreement'), { deduct: 0, ids: [] });
  assert.deepEqual(db.rows('FeeRecovery').map((r: any) => [r.status, r.amount, r.recoveredOnPayoutId]), Array(5).fill(['OPEN', 100, undefined]));
});

test('two payouts racing on an OPEN index snapshot cannot both take the same courier charge', async () => {
  charge();
  const client: any = db.client();
  // Both invocations read the same stale OPEN row, regardless of when their claim executes.
  const snapshot = { ...db.rows('FeeRecovery')[0] };
  const model = client.models.FeeRecovery;
  model.feeRecoveriesBySeller = async () => ({ data: [snapshot] });
  const racing = { ...client, models: { FeeRecovery: model } };
  const results = await Promise.all([recover('MILESTONE:one', 1000, racing), recover('MILESTONE:two', 1000, racing)]);
  assert.equal(results.reduce((sum, r) => sum + r.deduct, 0), 100);
});

test('a stale index on a retry still uses its existing claim on a courier charge', async () => {
  charge();
  const snapshot = { ...db.rows('FeeRecovery')[0] };
  await recover('MILESTONE:one');
  const client: any = db.client();
  const model = client.models.FeeRecovery;
  model.feeRecoveriesBySeller = async () => ({ data: [snapshot] });
  assert.deepEqual(await recover('MILESTONE:one', 1000, { ...client, models: { FeeRecovery: model } }), { deduct: 100, ids: [DCH] });
  assert.deepEqual(await recover('MILESTONE:two', 1000, { ...client, models: { FeeRecovery: model } }), { deduct: 0, ids: [] }, 'another payout reading the same stale row takes nothing');
});

test('a large courier charge does not hide a smaller one, and every page is read', async () => {
  charge('DCH-s1-RETURN-big', 5000); charge('DCH-s1-REWEIGH-small', 50);
  const client: any = db.client();
  const model = client.models.FeeRecovery;
  model.feeRecoveriesBySeller = async (_keys: unknown, options: any) => options.nextToken
    ? { data: [db.table('FeeRecovery').get('DCH-s1-REWEIGH-small')], nextToken: null }
    : { data: [db.table('FeeRecovery').get('DCH-s1-RETURN-big')], nextToken: 'page2' };
  const r = await recover('MILESTONE:one', 1000, { ...client, models: { FeeRecovery: model } });
  // The small charge is taken whole first; the room left (₦850 of the ₦900 cap) takes part of the large one.
  assert.deepEqual(r, { deduct: 900, ids: ['DCH-s1-REWEIGH-small', 'DCH-s1-RETURN-big'] });
  assert.equal(db.table('FeeRecovery').get('DCH-s1-RETURN-big')!.amount, 850);
  assert.deepEqual(stillOpen().map((x: any) => [x.id, x.amount, x.agreementId]), [['DCH-s1-RETURN-big~rest~MILESTONE:one', 4150, 'agreement']]);
});

test('unknown claim errors block the payout instead of silently omitting a courier charge', async () => {
  charge();
  const client = { ...db.client(), graphql: async () => ({ errors: [{ message: 'not authorized' }] }) };
  await assert.rejects(recover('MILESTONE:one', 1000, client), /could not be confirmed/);
  assert.equal(db.table('FeeRecovery').get(DCH)!.status, 'OPEN');
});

test('a courier charge bigger than one payout of its deal is taken in part, and the rest only from that deal’s later payouts', async () => {
  charge('DCH-s1-RETURN-big', 8000);
  const first = await recover('MILESTONE:one', 5000);
  assert.equal(first.deduct, 4900, 'all but the ₦100 always left to pay out');
  assert.equal((await recover('MILESTONE:one', 5000)).deduct, 4900, 'a retry takes the same part, not more');
  assert.deepEqual(stillOpen().map((r: any) => [r.id, r.amount]), [['DCH-s1-RETURN-big~rest~MILESTONE:one', 3100]], 'the rest stays on this deal');
  // A payout of another deal never takes the rest.
  assert.deepEqual(await applyFeeRecoveries(db.client(), 'seller', 'another-deal', 5000, 'AGREEMENT:another-deal'), { deduct: 0, ids: [] });
  assert.equal(stillOpen().length, 1);
  assert.equal((await recover('MILESTONE:two', 5000)).deduct, 3100);
  assert.equal(stillOpen().length, 0);
  const taken = db.rows('FeeRecovery').filter((r: any) => r.status === 'RECOVERED').reduce((s: number, r: any) => s + r.amount, 0);
  assert.equal(taken, 8000, 'exactly the charge, no more and no less');
});

test('money owed from an earlier deal is never taken from a payout, and the row stays open', async () => {
  debt();
  assert.deepEqual(await recover('MILESTONE:one'), { deduct: 0, ids: [] });
  assert.deepEqual(await recover('MILESTONE:two'), { deduct: 0, ids: [] });
  assert.deepEqual(await recover('MILESTONE:one'), { deduct: 0, ids: [] }, 'a retry takes nothing either');
  assert.equal(db.rows('FeeRecovery').length, 1);
  const row = db.table('FeeRecovery').get('fee')!;
  assert.equal(row.status, 'OPEN');
  assert.equal(row.amount, 100);
  assert.equal(row.recoveredOnPayoutId, undefined);
});

test('two payouts at the same moment take nothing from an open row', async () => {
  debt();
  const results = await Promise.all([recover('MILESTONE:one'), recover('MILESTONE:two')]);
  assert.equal(results.reduce((sum, r) => sum + r.deduct, 0), 0);
  assert.deepEqual(stillOpen().map((r: any) => [r.id, r.amount]), [['fee', 100]]);
});

test('a deduction this payout already recorded is applied again when the payout is retried, and by no other payout', async () => {
  claimed();
  assert.deepEqual(await recover('MILESTONE:one'), { deduct: 100, ids: ['fee'] });
  assert.deepEqual(await recover('MILESTONE:two'), { deduct: 0, ids: [] });
  assert.deepEqual(await recover('MILESTONE:one'), { deduct: 100, ids: ['fee'] }, 'the same on every retry');
  const row = db.table('FeeRecovery').get('fee')!;
  assert.equal(row.status, 'RECOVERED');
  assert.equal(row.recoveredOnPayoutId, 'MILESTONE:one');
  assert.equal(row.amount, 100);
  assert.equal(db.rows('FeeRecovery').length, 1);
});

test('legacy recovered rows are never charged again without a payout identity', async () => {
  db.seed('FeeRecovery', { ...debt(), status: 'RECOVERED', recoveredOnAgreementId: 'agreement' });
  assert.equal((await recover('MILESTONE:one')).deduct, 0);
});

test('a retry reads every page, takes only what this payout recorded, and leaves open rows alone', async () => {
  claimed('first', 300); claimed('second', 50); debt('owed', 5000);
  const client: any = db.client();
  const model = client.models.FeeRecovery;
  model.feeRecoveriesBySeller = async (_keys: unknown, options: any) => options.nextToken
    ? { data: [db.table('FeeRecovery').get('second')], nextToken: null }
    : { data: [db.table('FeeRecovery').get('first'), db.table('FeeRecovery').get('owed')], nextToken: 'page2' };
  const r = await recover('MILESTONE:one', 1000, { ...client, models: { FeeRecovery: model } });
  assert.deepEqual(r, { deduct: 350, ids: ['first', 'second'] });
  assert.deepEqual(stillOpen().map((x: any) => [x.id, x.amount]), [['owed', 5000]]);
  assert.equal(db.rows('FeeRecovery').length, 3);
});

test('a retry whose claim errors still applies the recorded deduction, and blocks the payout if the row cannot be read', async () => {
  claimed();
  const failing = { ...db.client(), graphql: async () => ({ errors: [{ message: 'not authorized' }] }) };
  assert.deepEqual(await recover('MILESTONE:one', 1000, failing), { deduct: 100, ids: ['fee'] }, 'the row itself confirms the claim');
  const base: any = db.client();
  const unreadable = { ...failing, models: { FeeRecovery: { feeRecoveriesBySeller: base.models.FeeRecovery.feeRecoveriesBySeller, get: async () => ({ errors: [{ message: 'timeout' }] }) } } };
  await assert.rejects(recover('MILESTONE:one', 1000, unreadable), /could not be confirmed/);
});

test('a retry is blocked when the row it recorded has since been put back to open', async () => {
  claimed();
  const snapshot = { ...db.table('FeeRecovery').get('fee')! };
  debt();
  const base: any = db.client();
  // The index still lists the row as this payout's; the row itself is open again, so the claim is refused.
  const stale = { graphql: async () => ({ errors: [{ message: 'ConditionalCheckFailedException' }] }),
    models: { FeeRecovery: { feeRecoveriesBySeller: async () => ({ data: [snapshot] }), get: base.models.FeeRecovery.get } } };
  await assert.rejects(recover('MILESTONE:one', 1000, stale), /could not be confirmed/);
  assert.equal(db.table('FeeRecovery').get('fee')!.status, 'OPEN');
});

test('money owed that is bigger than the payout is not taken in part, and no remainder row is made', async () => {
  debt('big', 8000);
  assert.deepEqual(await recover('AGREEMENT:one', 5000), { deduct: 0, ids: [] });
  assert.deepEqual(await recover('AGREEMENT:two', 5000), { deduct: 0, ids: [] });
  assert.deepEqual(db.rows('FeeRecovery').map((r: any) => [r.id, r.status, r.amount]), [['big', 'OPEN', 8000]]);
  assert.equal(db.rows('FeeRecovery').some((r: any) => String(r.id).includes('~rest~')), false);
});

test('a recorded deduction bigger than the payout is applied whole on a retry, with no remainder row', async () => {
  claimed('big', 4900, 'AGREEMENT:one');
  assert.deepEqual(await recover('AGREEMENT:one', 1000), { deduct: 4900, ids: ['big'] });
  assert.deepEqual(db.rows('FeeRecovery').map((r: any) => [r.id, r.status, r.amount]), [['big', 'RECOVERED', 4900]]);
});
