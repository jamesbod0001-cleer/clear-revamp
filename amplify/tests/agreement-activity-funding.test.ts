import test from 'node:test';
import assert from 'node:assert/strict';
import { wasFundedBeforeCancellation } from '../functions/shared/cancel';
import { FakeDb } from '../test-support/fake-backend';

test('an unpaid invitation never implies a refund, while a legacy collected charge does', async () => {
  const db = new FakeDb();
  const client = db.client();
  const previous = { id: 'deal', status: 'AWAITING_RECIPIENT' };
  assert.equal(await wasFundedBeforeCancellation(client, previous), false);
  db.seed('Transaction', { id: 'charge', agreementId: 'deal', type: 'CHARGE', status: 'SUCCESSFUL' });
  assert.equal(await wasFundedBeforeCancellation(client, previous), true);
  assert.equal(await wasFundedBeforeCancellation(client, { ...previous, paymentLinkId: 'link' }), false);
  assert.equal(await wasFundedBeforeCancellation(client, { ...previous, status: 'FUNDED' }), true);
});

test('retrying an accepted seller activity only ignores a duplicate row', async () => {
  const { createActivityRecord } = await import('../functions/shared/activity.utils');
  let savedId: string | undefined;
  const client = { models: { Activity: { create: async (input: { id: string }) => {
    savedId = input.id;
    return { errors: [{ errorType: 'DynamoDB:ConditionalCheckFailedException' }] };
  } } } };
  assert.equal(await createActivityRecord(client, 'seller', 'AGREEMENT', 'Agreement accepted',
    'Wait for payment.', 'deal', '₦3,000', undefined, 'seller-accepted-deal'), null);
  assert.equal(savedId, 'seller-accepted-deal');
});
