import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/reconcile-ledger/handler');
test('reconciliation retains pending movements older than its recent lookback', async () => {
  db.tables.clear(); installFlutterwave();
  db.seed('Agreement', { id: 'a', status: 'CANCELLED', amount: 1000, currency: 'NGN' });
  db.seed('Refund', { id: 'old-refund', agreementId: 'a', amount: 1000, currency: 'NGN', status: 'PENDING', createdAt: new Date(Date.now() - 10 * 86400000).toISOString() });
  const result = await handler();
  assert.equal(result.stuck, 1); assert.equal(result.mismatches, 1);
  assert.equal(db.rows('Agreement')[0].payoutHoldReason, 'LEDGER_MISMATCH');
});

test('a verified provider outcome repairs a missed payout callback instead of remaining stuck', async () => {
  db.tables.clear();
  const id = 'abcd1234-ffff', reference = 'abcd1234-ref';
  db.seed('Agreement', { id, status: 'PROCESSING_RELEASE', amount: 1000, currency: 'NGN' });
  db.seed('Transaction', { id: 'tx', agreementId: id, reference, flutterwaveId: 'chg_1', status: 'SUCCESSFUL', createdAt: new Date().toISOString() });
  db.seed('Payout', { id: 'p', reference: 'p-ref', flutterwaveId: 'trf_1', agreementId: id, amount: 1000, currency: 'NGN', status: 'PENDING', createdAt: new Date(Date.now() - 10 * 86400000).toISOString() });
  installFlutterwave({ charges: { chg_1: { id: 'chg_1', amount: 1250, currency: 'NGN', reference, status: 'succeeded', meta: { cleer_agreement_id: id } } }, transferRecords: { trf_1: { id: 'trf_1', reference: 'p-ref', amount: 1000, destination_currency: 'NGN', status: 'SUCCESSFUL' } } });
  const result = await handler();
  assert.equal(result.stuck, 0); assert.equal(result.mismatches, 0);
  assert.equal(db.rows('Payout')[0].status, 'SUCCESSFUL'); assert.equal(db.rows('Agreement')[0].status, 'RELEASED');
});

test('reconciliation finds a collected payment by its durable reference when the initiation response was lost', async () => {
  db.tables.clear();
  const id = 'abcd1234-ffff', reference = 'abcd1234-lost-response';
  db.seed('Agreement', { id, status: 'AWAITING_FUNDING', initiatorRole: 'SENDER', acceptedAt: '2026-01-01T00:00:00Z', amount: 1000, currency: 'NGN', senderId: 'buyer', recipientId: 'seller' });
  db.seed('Transaction', { id: 'intent', agreementId: id, reference, flutterwaveId: `requested_${reference}`, status: 'PENDING', createdAt: new Date(Date.now() - 7 * 86400000).toISOString() });
  // The buyer pays the deal amount plus the Cleer fee: a payment of the bare amount would not fund the deal.
  installFlutterwave({ charges: { chg_recovered: { id: 'chg_recovered', amount: 1250, currency: 'NGN', reference, status: 'succeeded', meta: { cleer_agreement_id: id } } } });
  const result = await handler();
  assert.equal(result.collectionFailures, 0);
  assert.equal(db.rows('Transaction')[0].flutterwaveId, 'chg_recovered');
  assert.equal(db.rows('Transaction')[0].status, 'SUCCESSFUL');
  assert.equal(db.rows('Agreement')[0].status, 'IN_PROGRESS');
});

test('a refund the provider reports as failed opens a staff case and tells the buyer, once', async () => {
  db.tables.clear();
  const id = 'abcd1234-ffff', reference = 'abcd1234-ref';
  db.seed('Agreement', { id, status: 'CANCELLED', cancelReason: 'STOCK_UNAVAILABLE', amount: 1000, currency: 'NGN', senderId: 'buyer', recipientId: 'seller' });
  db.seed('Transaction', { id: 'tx', agreementId: id, reference, flutterwaveId: 'chg_1', status: 'SUCCESSFUL', createdAt: new Date().toISOString() });
  db.seed('Refund', { id: 'r', agreementId: id, chargeId: 'chg_1', flutterwaveRefundId: 'rfd_1', amount: 1000, currency: 'NGN', status: 'PENDING', createdAt: new Date().toISOString() });
  installFlutterwave({ charges: { chg_1: { id: 'chg_1', amount: 1000, currency: 'NGN', reference, status: 'succeeded', meta: { cleer_agreement_id: id } } }, refundRecords: { rfd_1: { id: 'rfd_1', charge_id: 'chg_1', amount_refunded: 1000, status: 'failed' } } });
  await handler();
  await handler();
  assert.equal(db.rows('Refund')[0].status, 'FAILED');
  assert.deepEqual(db.rows('ExceptionCase').map(c => c.id).filter(c => c.startsWith('REFUND-')), ['REFUND-FAILED-r']);
  assert.deepEqual(db.rows('Activity').filter(r => r.heading === 'Refund delayed').map(r => r.userId), ['buyer']);
});

test('a stuck item gets one open case, even when that case is not on the first page read', async () => {
  db.tables.clear(); installFlutterwave();
  db.seed('Agreement', { id: 'a', status: 'CANCELLED', amount: 1000, currency: 'NGN' });
  db.seed('Refund', { id: 'old-refund', agreementId: 'a', amount: 1000, currency: 'NGN', status: 'PENDING', createdAt: new Date(Date.now() - 10 * 86400000).toISOString() });
  const shared = (globalThis as any).__fakeClient, models = shared.models;
  shared.models = new Proxy({}, { get: (_t, name: string) => name !== 'ExceptionCase' ? models[name]
    : new Proxy(models[name], { get: (t: any, prop: string) => prop !== 'list' ? t[prop]
      : async (args: any) => args?.nextToken ? t.list(args) : { data: [], nextToken: 'page-2' } }) });
  try { await handler(); await handler(); } finally { shared.models = models; }
  assert.equal(db.rows('ExceptionCase').filter(c => String(c.summary).startsWith('Stuck for over 6 hours')).length, 1);
});

test('payouts are checked before collections, and a run short of time hands the rest on instead of stopping', async () => {
  db.tables.clear();
  const id = 'abcd1234-ffff', reference = 'abcd1234-ref';
  db.seed('Agreement', { id, status: 'PROCESSING_RELEASE', amount: 1000, currency: 'NGN' });
  db.seed('Transaction', { id: 'tx', agreementId: id, reference, flutterwaveId: 'chg_1', status: 'SUCCESSFUL', createdAt: new Date().toISOString() });
  db.seed('Payout', { id: 'p', reference: 'p-ref', flutterwaveId: 'trf_1', agreementId: id, amount: 1000, currency: 'NGN', status: 'PENDING', createdAt: new Date().toISOString() });
  for (let i = 0; i < 6; i++) {
    db.seed('Agreement', { id: `c${i}`, status: 'AWAITING_FUNDING', amount: 1000, currency: 'NGN' });
    db.seed('Transaction', { id: `slow-${i}`, agreementId: `c${i}`, reference: `slow-ref-${i}`, flutterwaveId: `chg_slow${i}`, status: 'PENDING', createdAt: new Date().toISOString() });
  }
  installFlutterwave({ charges: { chg_1: { id: 'chg_1', amount: 1250, currency: 'NGN', reference, status: 'succeeded', meta: { cleer_agreement_id: id } } }, transferRecords: { trf_1: { id: 'trf_1', reference: 'p-ref', amount: 1000, destination_currency: 'NGN', status: 'SUCCESSFUL' } } });
  // Each collection check is slow, as a busy provider is.
  const provider = globalThis.fetch, calls: string[] = [];
  globalThis.fetch = (async (url: string, init?: RequestInit) => {
    calls.push(String(url));
    if (String(url).includes('/charges/chg_slow')) await new Promise(r => setTimeout(r, 40));
    return provider(url, init);
  }) as typeof fetch;
  const { LambdaClient } = await import('@aws-sdk/client-lambda');
  const send = LambdaClient.prototype.send, handedOn: any[] = [];
  (LambdaClient.prototype as any).send = async (command: any) => { handedOn.push(JSON.parse(Buffer.from(command.input.Payload).toString())); return {}; };
  process.env.AWS_LAMBDA_FUNCTION_NAME = 'reconcile-ledger-test';
  try {
    // 90 seconds are kept back for handing on: this run has about 100 ms of work in it.
    const startedAt = Date.now();
    const first: any = await handler({}, { getRemainingTimeInMillis: () => 90_100 - (Date.now() - startedAt) });
    assert.equal(db.rows('Payout')[0].status, 'SUCCESSFUL');
    const slow = () => calls.filter(u => u.includes('/charges/chg_slow')).length;
    assert.ok(calls.findIndex(u => u.includes('/transfers/trf_1')) < calls.findIndex(u => u.includes('/charges/chg_slow')), 'the payout is checked before any collection');
    assert.equal(first.handedOn, 'collections');
    assert.equal(handedOn.length, 1);
    assert.equal(handedOn[0].phase, 'collections');
    const doneFirst = slow();
    assert.ok(doneFirst > 0 && doneFirst < 6, `some, not all, collections checked in the first run (${doneFirst})`);
    // The next run carries on after the last collection checked: none twice, none missed, payouts not again.
    const second: any = await handler(handedOn[0]);
    assert.equal(second.handedOn, null);
    assert.equal(slow(), 6);
    assert.equal(new Set(calls.filter(u => u.includes('/charges/chg_slow'))).size, 6);
    assert.equal(calls.filter(u => u.includes('/transfers/trf_1')).length, 1);
  } finally {
    (LambdaClient.prototype as any).send = send;
    delete process.env.AWS_LAMBDA_FUNCTION_NAME;
  }
});

test('a run that cannot hand on says the work was left undone', async () => {
  db.tables.clear(); installFlutterwave();
  db.seed('Agreement', { id: 'c0', status: 'AWAITING_FUNDING', amount: 1000, currency: 'NGN' });
  db.seed('Transaction', { id: 'slow-0', agreementId: 'c0', reference: 'slow-ref-0', flutterwaveId: 'chg_slow0', status: 'PENDING', createdAt: new Date().toISOString() });
  const { Logger } = await import('@aws-lambda-powertools/logger');
  const error = Logger.prototype.error, logged: string[] = [];
  (Logger.prototype as any).error = function (message: string, ...rest: any[]) { logged.push(message); return (error as any).call(this, message, ...rest); };
  try {
    const result: any = await handler({}, { getRemainingTimeInMillis: () => 1000 });
    assert.equal(result.handedOn, 'collections');
  } finally { Logger.prototype.error = error; }
  assert.ok(logged.some(l => l.includes('RECONCILE_INCOMPLETE')), 'the alarm message is logged');
});

test('insurance payouts and bank-check returns have no deal, so the deal ledger check leaves them alone', async () => {
  db.tables.clear(); installFlutterwave();
  db.seed('Payout', { id: 'CLRV-REF-c1', reference: 'CLRV-REF-c1', agreementId: 'BANK_CHECK', amount: 40, currency: 'NGN', status: 'SUCCESSFUL', createdAt: new Date().toISOString() });
  db.seed('Payout', { id: 'INSURE-a1', reference: 'INSURE-a1', agreementId: 'INSURANCE', amount: 5000, currency: 'NGN', status: 'SUCCESSFUL', createdAt: new Date().toISOString() });
  const result = await handler();
  assert.equal(result.mismatches, 0);
});
