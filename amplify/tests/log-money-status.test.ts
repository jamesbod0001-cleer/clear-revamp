import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { marshall } from '@aws-sdk/util-dynamodb';
import { FakeDb } from '../test-support/fake-backend';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/log-money-status/handler');

beforeEach(() => {
  db.tables.clear();
  db.seed('Agreement', { id: 'agreement-1', participants: ['buyer-1', 'seller-1'] });
});

function stream(oldItem: Record<string, unknown> | null, newItem: Record<string, unknown>) {
  return {
    Records: [{
      eventID: 'event-1',
      eventName: oldItem ? 'MODIFY' : 'INSERT',
      dynamodb: {
        SequenceNumber: 'sequence-1',
        ...(oldItem ? { OldImage: marshall(oldItem) } : {}),
        NewImage: marshall(newItem),
      },
    }],
  } as any;
}

test('transaction status history resolves agreement participants and preserves the actor', async () => {
  const event = stream(
    { id: 'transaction-1', status: 'PENDING', paymentMethodType: 'CARD' },
    {
      id: 'transaction-1', agreementId: 'agreement-1', status: 'SUCCESSFUL',
      paymentMethodType: 'CARD', lastUpdatedBy: 'FLUTTERWAVE_WEBHOOK',
    },
  );
  const result = await handler(event, {} as any, () => {}) as any;
  await handler(event, {} as any, () => {});

  assert.deepEqual(result.batchItemFailures, []);
  assert.deepEqual(db.rows('StatusHistory').map(({ entityId, entityType, oldStatus, newStatus, changedBy, participants }) =>
    ({ entityId, entityType, oldStatus, newStatus, changedBy, participants })), [{
    entityId: 'transaction-1',
    entityType: 'TRANSACTION',
    oldStatus: 'PENDING',
    newStatus: 'SUCCESSFUL',
    changedBy: 'FLUTTERWAVE_WEBHOOK',
    participants: ['buyer-1', 'seller-1'],
  }]);
});

test('initial payout status is logged once with its supplied system actor', async () => {
  const payout = {
    id: 'payout-1', agreementId: 'agreement-1', reference: 'ref-1',
    recipientAccountNumber: '1234567890', status: 'PENDING',
    participants: ['buyer-1', 'seller-1'], lastUpdatedBy: 'SYSTEM:PAYOUT_SWEEPER',
  };
  await handler(stream(null, payout), {} as any, () => {});
  await handler(stream(payout, { ...payout, flutterwaveId: 'transfer-1' }), {} as any, () => {});

  assert.equal(db.rows('StatusHistory').length, 1);
  assert.equal(db.rows('StatusHistory')[0].changedBy, 'SYSTEM:PAYOUT_SWEEPER');
  assert.equal(db.rows('StatusHistory')[0].oldStatus, null);
});

test('refund status history is linked to its agreement participants', async () => {
  await handler(stream(null, {
    id: 'refund-1', agreementId: 'agreement-1', transactionId: 'transaction-1',
    chargeId: 'charge-1', status: 'PENDING', participants: ['buyer-1', 'seller-1'],
    lastUpdatedBy: 'SYSTEM:REFUND_PROCESSOR',
  }), {} as any, () => {});
  assert.equal(db.rows('StatusHistory')[0].entityType, 'REFUND');
  assert.equal(db.rows('StatusHistory')[0].changedBy, 'SYSTEM:REFUND_PROCESSOR');
});
