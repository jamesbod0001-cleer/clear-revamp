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
  installFlutterwave({ charges: { chg_1: { id: 'chg_1', amount: 1020, currency: 'NGN', reference, status: 'succeeded', meta: { cleer_agreement_id: id } } }, transferRecords: { trf_1: { id: 'trf_1', reference: 'p-ref', amount: 1000, destination_currency: 'NGN', status: 'SUCCESSFUL' } } });
  const result = await handler();
  assert.equal(result.stuck, 0); assert.equal(result.mismatches, 0);
  assert.equal(db.rows('Payout')[0].status, 'SUCCESSFUL'); assert.equal(db.rows('Agreement')[0].status, 'RELEASED');
});

test('reconciliation finds a collected payment by its durable reference when the initiation response was lost', async () => {
  db.tables.clear();
  const id = 'abcd1234-ffff', reference = 'abcd1234-lost-response';
  db.seed('Agreement', { id, status: 'AWAITING_FUNDING', initiatorRole: 'SENDER', acceptedAt: '2026-01-01T00:00:00Z', amount: 1000, currency: 'NGN', senderId: 'buyer', recipientId: 'seller' });
  db.seed('Transaction', { id: 'intent', agreementId: id, reference, flutterwaveId: `requested_${reference}`, status: 'PENDING', createdAt: new Date(Date.now() - 7 * 86400000).toISOString() });
  // The buyer pays the deal amount plus their 2% payment fee: a payment of the bare amount would not fund the deal.
  installFlutterwave({ charges: { chg_recovered: { id: 'chg_recovered', amount: 1020, currency: 'NGN', reference, status: 'succeeded', meta: { cleer_agreement_id: id } } } });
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
