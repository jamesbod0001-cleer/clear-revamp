import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { marshall } from '@aws-sdk/util-dynamodb';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';

// A staged deal cancelled after the buyer released a stage refunds only the money still held. A released stage is
// the seller's, whether its payout has gone, is on its way, or is still waiting out the pause.
process.env.PAYOUT_SEND_COST_NGN = '0';
process.env.REFUND_SEND_COST_NGN = '0';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler: refunds } = await import('../functions/process-refund/handler');
const { cancelAction } = await import('../functions/shared/cancel');

const ID = 'stage-deal-1';
const charge = { id: 'chg_1', status: 'succeeded', amount: 1250, currency: 'NGN', reference: 'stage-ref-1', meta: { cleer_agreement_id: ID } };

function seed(stage1: Record<string, unknown>) {
  const a = db.seed('Agreement', { id: ID, amount: 1000, currency: 'NGN', status: 'IN_PROGRESS', disbursementType: 'MILESTONES', senderId: 'buyer', recipientId: 'seller',
    initiatorRole: 'SENDER', initiatorId: 'buyer', participants: ['buyer', 'seller'], recipientAccountNumber: '0123456789', recipientBankCode: '058', feeBearer: 'RECIPIENT' });
  db.seed('Transaction', { id: 't1', agreementId: ID, reference: 'stage-ref-1', flutterwaveId: 'chg_1', status: 'SUCCESSFUL', amount: 1250, owner: 'buyer' });
  db.seed('Milestone', { id: 'm1', agreementId: ID, name: 'Design', amount: 600, order: 0, participants: ['buyer', 'seller'], ...stage1 });
  db.seed('Milestone', { id: 'm2', agreementId: ID, name: 'Build', amount: 400, order: 1, status: 'PENDING', participants: ['buyer', 'seller'] });
  return a;
}

const stream = (o: Record<string, unknown>, n: Record<string, unknown>) => {
  db.seed('Agreement', n);
  return { Records: [{ eventName: 'MODIFY', dynamodb: { SequenceNumber: '1', OldImage: marshall(o, { removeUndefinedValues: true }), NewImage: marshall(n, { removeUndefinedValues: true }) } }] } as any;
};

beforeEach(() => { db.tables.clear(); });

test('a stage released but still waiting for its payout is left out of the refund, and staff are told', async () => {
  const a = seed({ status: 'PROCESSING_RELEASE', releaseEligibleAt: new Date(Date.now() + 3_600_000).toISOString() });
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  await refunds(stream(a, { ...a, status: 'CANCELLED', cancelReason: 'DISPUTE_BUYER' }), {} as any, () => {});
  assert.equal(flw.refunds.length, 1);
  assert.equal(flw.refunds[0].amount, 400, 'only the stage still held: 1,250 charged less the 600 released stage and the 250 fee');
  assert.ok(db.rows('ExceptionCase').some((c: any) => c.id === 'STAGE-RELEASED-AT-CANCEL-m1'));
});

test('a paid stage is left out at its agreed amount, not the smaller payout figure', async () => {
  // The payout row holds 600 less the seller's fee share. Refunding against it would give the buyer that share back.
  const a = seed({ status: 'RELEASED' });
  db.seed('Payout', { id: 'MLS-m1', agreementId: ID, milestoneId: 'm1', amount: 585, fee: 0, currency: 'NGN', status: 'SUCCESSFUL' });
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  await refunds(stream(a, { ...a, status: 'CANCELLED', cancelReason: 'DISPUTE_BUYER' }), {} as any, () => {});
  assert.equal(flw.refunds.length, 1);
  assert.equal(flw.refunds[0].amount, 400);
  assert.equal(db.rows('ExceptionCase').filter((c: any) => String(c.id).startsWith('STAGE-RELEASED')).length, 0, 'a paid stage needs nothing from staff');
});

test('neither side can agree to cancel while a released stage waits for its payout', async () => {
  seed({ status: 'PROCESSING_RELEASE', releaseEligibleAt: new Date(Date.now() + 3_600_000).toISOString() });
  db.seed('User', { id: 'buyer' }); db.seed('User', { id: 'seller' });
  const o: any = await cancelAction(db.client(), 'buyer', 'cancelOptions', { agreementId: ID });
  assert.equal(o.canRequest, false);
  await assert.rejects(cancelAction(db.client(), 'buyer', 'cancelRequest', { agreementId: ID, reason: 'Changed my mind' }), /STAGE_PAYOUT_DUE/);
  // A request made before the release cannot be accepted until the stage is paid.
  db.seed('Agreement', { ...db.table('Agreement').get(ID)!, cancelRequestStatus: 'PENDING', cancelRequestedById: 'buyer', cancelRequestReason: 'Changed my mind' });
  await assert.rejects(cancelAction(db.client(), 'seller', 'cancelRespond', { agreementId: ID, accept: true }), /STAGE_PAYOUT_DUE/);
  assert.equal(db.table('Agreement').get(ID)!.status, 'IN_PROGRESS');
});
