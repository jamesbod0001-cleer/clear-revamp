import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// Payment matching and the payout run read by index. A whole-table read of a money table fails this file,
// because at real volume such a read outlasts the webhook's time limit.
const db = new FakeDb();
const client = db.client();
const models: any = client.models;
client.models = new Proxy({}, { get: (_t, name: string) => !['Transaction', 'Payout', 'Refund'].includes(name) ? models[name]
  : new Proxy(models[name], { get: (t: any, prop: string) => prop === 'list'
    ? async () => { throw new Error(`${name}.list scanned the table`); } : t[prop] }) });
(globalThis as any).__fakeClient = client;
const lookups = await import('../functions/flutterwave-webhook/db.utils');
const { createFundingDeps } = await import('../functions/shared/funding-deps');

db.seed('Transaction', { id: 't1', agreementId: 'a1', reference: 'ref-1', status: 'SUCCESSFUL', amount: 5000 });
db.seed('Transaction', { id: 't2', agreementId: 'a1', reference: 'ref-2', status: 'FAILED', amount: 5000 });
db.seed('Transaction', { id: 't3', agreementId: 'a2', reference: 'ref-3', status: 'SUCCESSFUL', amount: 7000 });
db.seed('Payout', { id: 'p1', agreementId: 'a1', reference: 'pay-1', status: 'PENDING', amount: 4900 });
db.seed('Refund', { id: 'r1', agreementId: 'a1', chargeId: 'chg-1', flutterwaveRefundId: 'rfd-1', status: 'PENDING', amount: 100 });
db.seed('Refund', { id: 'r2', agreementId: 'a1', chargeId: 'chg-2', status: 'SUCCESSFUL', amount: 200 });

test('the webhook finds a payment, a payout and a refund without reading a whole table', async () => {
  assert.equal((await lookups.findTransactionByRef('ref-3')).id, 't3');
  assert.equal(await lookups.findTransactionByRef('missing'), undefined);
  assert.equal((await lookups.findPayoutByRef('pay-1')).id, 'p1');
  assert.equal((await lookups.findRefundByFlwIdOrChargeId('rfd-1', 'chg-1', 100))!.id, 'r1');
  // A refund that is no longer pending is not a candidate for a provider id it never had.
  assert.equal(await lookups.findRefundByFlwIdOrChargeId('rfd-9', 'chg-2', 200), null);
});

test('the funding check reads only the deal’s successful payments, by index', async () => {
  const deps = createFundingDeps(client, 'token', 'testing');
  const rows = await deps.listSuccessfulTransactions('a1');
  assert.deepEqual(rows.map((r: any) => r.id), ['t1']);
});
