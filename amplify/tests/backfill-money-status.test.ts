import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/backfill-money-status/handler');
const confirmation = 'I understand these are snapshots, not historical events';

beforeEach(() => {
  db.tables.clear();
  db.seed('Agreement', { id: 'agreement-1', participants: ['buyer-1', 'seller-1'] });
  db.seed('Transaction', { id: 'transaction-1', agreementId: 'agreement-1', status: 'SUCCESSFUL' });
  db.seed('Payout', { id: 'payout-1', agreementId: 'agreement-1', status: 'PENDING', participants: ['buyer-1', 'seller-1'] });
  db.seed('Refund', { id: 'refund-1', agreementId: 'agreement-1', status: 'FAILED' });
});

test('dry run reports eligible legacy records without writing history', async () => {
  const result = await handler({ model: 'Transaction' });
  assert.equal(result.apply, false);
  assert.equal(result.summary.eligible, 1);
  assert.equal(db.rows('StatusHistory').length, 0);
});

test('explicit apply writes truthful, idempotent current-state snapshots', async () => {
  const event = (model: string) => ({ model, apply: true, confirmation });
  const result = await handler(event('Transaction'));
  await handler(event('Transaction'));
  await handler(event('Payout'));
  await handler(event('Refund'));
  await handler(event('Payout'));
  await handler(event('Refund'));

  assert.equal(result.apply, true);
  assert.equal(db.rows('StatusHistory').length, 3);
  assert.deepEqual(db.rows('StatusHistory').map(({ entityType, entityId, context, oldStatus, newStatus, changedBy, participants }) =>
    ({ entityType, entityId, context, oldStatus, newStatus, changedBy, participants })).sort((a, b) => a.entityType.localeCompare(b.entityType)), [
    { entityType: 'PAYOUT', entityId: 'payout-1', context: 'LEGACY_SNAPSHOT', oldStatus: null, newStatus: 'PENDING', changedBy: 'UNKNOWN_LEGACY', participants: ['buyer-1', 'seller-1'] },
    { entityType: 'REFUND', entityId: 'refund-1', context: 'LEGACY_SNAPSHOT', oldStatus: null, newStatus: 'FAILED', changedBy: 'UNKNOWN_LEGACY', participants: ['buyer-1', 'seller-1'] },
    { entityType: 'TRANSACTION', entityId: 'transaction-1', context: 'LEGACY_SNAPSHOT', oldStatus: null, newStatus: 'SUCCESSFUL', changedBy: 'UNKNOWN_LEGACY', participants: ['buyer-1', 'seller-1'] },
  ]);
});

test('apply requires explicit acknowledgement that snapshots are not history', async () => {
  await assert.rejects(handler({ model: 'Transaction', apply: true }), /requires confirmation/);
  assert.equal(db.rows('StatusHistory').length, 0);
});

test('only supported money models and bounded page limits are accepted', async () => {
  await assert.rejects(handler({ model: 'Agreement' }), /Specify model/);
  await assert.rejects(handler({ model: 'Transaction', limit: 101 }), /Page limit/);
});
