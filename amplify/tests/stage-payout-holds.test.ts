import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';

// A stage payout waits out a pause after the buyer releases it. A hold placed in that pause (a cancel under review, a
// safety or staff hold, the seller's limit) must stop the stage payout, as it stops a one-off payout.
process.env.PAYOUT_SEND_COST_NGN = '0';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler: payouts } = await import('../functions/process-payouts/handler');

const ID = 'stage-hold-1';
const past = new Date(Date.now() - 60_000).toISOString();
const charge = { id: 'chg_1', status: 'succeeded', amount: 1000, currency: 'NGN', reference: 'stage-hold-ref', meta: { cleer_agreement_id: ID } };

function seed(agreement: Record<string, unknown> = {}) {
  db.seed('Agreement', { id: ID, amount: 1000, currency: 'NGN', status: 'IN_PROGRESS', disbursementType: 'MILESTONES', senderId: 'buyer', recipientId: 'seller',
    initiatorRole: 'SENDER', initiatorId: 'buyer', participants: ['buyer', 'seller'], recipientAccountNumber: '0123456789', recipientBankCode: '058', activeMilestoneId: 'm1', ...agreement });
  db.seed('Transaction', { id: 't1', agreementId: ID, reference: 'stage-hold-ref', flutterwaveId: 'chg_1', status: 'SUCCESSFUL', amount: 1000, owner: 'buyer' });
  db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Person', accountStatus: 'ACTIVE' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', accountName: 'Seller Person', userId: 'seller', currency: 'NGN' });
  db.seed('Milestone', { id: 'm1', agreementId: ID, name: 'Design', amount: 600, order: 0, status: 'PROCESSING_RELEASE', releaseEligibleAt: past,
    participants: ['buyer', 'seller'], agreement: async () => ({ data: db.table('Agreement').get(ID) }) });
  db.seed('Milestone', { id: 'm2', agreementId: ID, name: 'Build', amount: 400, order: 1, status: 'PENDING', participants: ['buyer', 'seller'] });
}

beforeEach(() => { db.tables.clear(); });

test('a released stage with no hold is paid', async () => {
  seed();
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  await payouts({});
  assert.equal(flw.transfers.length, 1);
  assert.equal(flw.transfers[0].payment_instruction.amount.value, 600);
});

test('a release hold placed during the pause stops the stage payout before anything is taken for it', async () => {
  seed({ autoReleaseBlocked: true, autoReleaseBlockReason: 'CANCEL_REVIEW' });
  // A courier charge staff put on the seller for this deal, settled from its next payout.
  db.seed('FeeRecovery', { id: 'DCH-1', sellerId: 'seller', agreementId: ID, amount: 50, status: 'OPEN' });
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  await payouts({});
  assert.equal(flw.transfers.length, 0);
  assert.equal(db.rows('Payout').length, 0);
  // The hold is seen before the payout is prepared, so the charge is not marked as taken from a payout never sent.
  assert.equal(db.table('FeeRecovery').get('DCH-1')!.status, 'OPEN');
});

test('the stage payout goes once the hold is lifted', async () => {
  seed({ autoReleaseBlocked: true, autoReleaseBlockReason: 'CANCEL_REVIEW' });
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  await payouts({});
  db.seed('Agreement', { ...db.table('Agreement').get(ID)!, autoReleaseBlocked: false, autoReleaseBlockReason: null });
  await payouts({});
  assert.equal(flw.transfers.length, 1);
});
