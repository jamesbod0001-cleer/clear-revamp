import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { marshall } from '@aws-sdk/util-dynamodb';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();

const { handler: payouts } = await import('../functions/process-payouts/handler');
const { handler: refunds } = await import('../functions/process-refund/handler');

const AGREEMENT_ID = 'abcd1234-ffff';
const REF = 'abcd1234-ref';
const past = new Date(Date.now() - 60_000).toISOString();

const realCharge = { id: 'chg_1', status: 'succeeded', amount: 1020, currency: 'NGN', reference: REF, meta: { cleer_agreement_id: AGREEMENT_ID } };

function seed(agreement: Record<string, unknown> = {}, tx: Record<string, unknown> = {}) {
  db.tables.clear();
  const a = db.seed('Agreement', {
    id: AGREEMENT_ID, amount: 1000, currency: 'NGN', status: 'PROCESSING_RELEASE', releaseEligibleAt: past, senderId: 'buyer', recipientId: 'seller',
    initiatorRole: 'SENDER', initiatorId: 'buyer', participants: ['buyer', 'seller'], recipientAccountNumber: '0123456789', recipientBankCode: '058', disbursementType: 'ONE_TIME', ...agreement,
  });
  db.seed('Transaction', { id: 't1', agreementId: AGREEMENT_ID, reference: REF, flutterwaveId: 'chg_1', status: 'SUCCESSFUL', amount: 1020, owner: 'buyer', ...tx });
  db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Person', accountStatus: 'ACTIVE' });
  db.seed('User', { id: 'buyer', firstName: 'Buyer', lastName: 'Person', phoneNumber: '+234' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', accountName: 'Seller Person', userId: 'seller' });
  return a;
}

const stream = (o: Record<string, unknown>, n: Record<string, unknown>) => ({ Records: [{ eventName: 'MODIFY', dynamodb: { OldImage: marshall(o, { removeUndefinedValues: true }), NewImage: marshall(n, { removeUndefinedValues: true }) } }] }) as any;

beforeEach(() => { db.tables.clear(); });

test('a genuinely funded release pays the seller exactly once', async () => {
  seed();
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  await payouts({});
  assert.equal(flw.transfers.length, 1);
  assert.equal(flw.transfers[0].payment_instruction.amount.value, 1000);
  assert.equal(db.rows('Payout').length, 1);
});

test('two milestones deduct a seller debt once across retries and repeat sweeps', async () => {
  const a = seed({ status: 'IN_PROGRESS', disbursementType: 'MILESTONE' });
  db.seed('FeeRecovery', { id: 'fee1', sellerId: 'seller', amount: 100, status: 'OPEN' });
  for (const id of ['m1', 'm2']) db.seed('Milestone', {
    id, agreementId: AGREEMENT_ID, amount: 500, status: 'PROCESSING_RELEASE', releaseEligibleAt: past,
    participants: ['buyer', 'seller'], agreement: async () => ({ data: a }),
  });
  let first = true;
  const flw = installFlutterwave({ charges: { chg_1: realCharge }, transferResponse: () => {
    if (first) { first = false; return new Response(JSON.stringify({ status: 'failed' }), { status: 400 }); }
    return new Response(JSON.stringify({ status: 'success', data: { id: 'trf' } }), { status: 200 });
  } });
  await payouts({}); await payouts({}); await payouts({});
  assert.deepEqual(flw.transfers.map(t => t.payment_instruction.amount.value), [400, 500, 400]);
  assert.equal(db.rows('FeeRecovery')[0].recoveredOnPayoutId, 'MILESTONE:m1');
  assert.equal(db.rows('Payout').filter(p => p.status === 'PENDING').reduce((sum, p) => sum + p.amount, 0), 900);
});

test('seller gateway fee uses the agreed amount before recovering older debts', async () => {
  seed({ feeBearer: 'RECIPIENT' });
  db.seed('FeeRecovery', { id: 'fee1', sellerId: 'seller', amount: 100, status: 'OPEN' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  assert.equal(flw.transfers[0].payment_instruction.amount.value, 880);
});

test('fee recovery leaves the minimum payout after the seller gateway fee', async () => {
  seed({ feeBearer: 'RECIPIENT' });
  db.seed('FeeRecovery', { id: 'fee1', sellerId: 'seller', amount: 890, status: 'OPEN' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  assert.equal(flw.transfers[0].payment_instruction.amount.value, 980);
  assert.equal(db.rows('FeeRecovery')[0].status, 'OPEN');
});

test('a forged successful transaction pays nothing and holds the agreement', async () => {
  seed({}, { flutterwaveId: 'chg_fake' });
  const flw = installFlutterwave({ charges: {} });
  await payouts({});
  assert.equal(flw.transfers.length, 0);
  assert.equal(db.table('Agreement').get(AGREEMENT_ID)!.payoutHold, true);
});

test('₦1 charged against a ₦1,000 agreement pays nothing', async () => {
  seed();
  const flw = installFlutterwave({ charges: { chg_1: { ...realCharge, amount: 1 } } });
  await payouts({});
  assert.equal(flw.transfers.length, 0);
});

test('someone else\'s charge pays nothing', async () => {
  seed();
  const flw = installFlutterwave({ charges: { chg_1: { ...realCharge, meta: { cleer_agreement_id: 'other' } } } });
  await payouts({});
  assert.equal(flw.transfers.length, 0);
});

test('paying yourself is refused', async () => {
  seed({ senderId: 'seller' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  assert.equal(flw.transfers.length, 0);
});

test('a frozen seller is not paid', async () => {
  seed();
  db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Person', accountStatus: 'FROZEN' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  assert.equal(flw.transfers.length, 0);
});

test('a bank account in another name is not paid, whatever the app saved', async () => {
  seed();
  const flw = installFlutterwave({ charges: { chg_1: realCharge }, accountName: 'Somebody Else' });
  await payouts({});
  assert.equal(flw.transfers.length, 0);
  assert.equal(db.table('Agreement').get(AGREEMENT_ID)!.payoutHoldReason, 'NAME_MISMATCH');
});

test('a 500 from the provider never sends a second transfer', async () => {
  seed();
  const flw = installFlutterwave({ charges: { chg_1: realCharge }, transferResponse: () => new Response('oops', { status: 502 }) });
  await payouts({});
  await payouts({});
  await payouts({});
  assert.equal(flw.transfers.length, 1);
  assert.equal(db.rows('Payout')[0].status, 'PENDING');
});

test('a clear refusal can retry under a new reference', async () => {
  seed();
  let first = true;
  const flw = installFlutterwave({ charges: { chg_1: realCharge }, transferResponse: () => {
    if (first) { first = false; return new Response(JSON.stringify({ status: 'failed', message: 'bad' }), { status: 400 }); }
    return new Response(JSON.stringify({ status: 'success', data: { id: 'trf' } }), { status: 200 });
  } });
  await payouts({});
  await payouts({});
  assert.equal(flw.transfers.length, 2);
  assert.notEqual(flw.transfers[0].reference, flw.transfers[1].reference);
});

test('a buyer-wins refund returns the charge once', async () => {
  const a = seed({ status: 'DISPUTED' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  const cancelled = { ...a, status: 'CANCELLED', cancelReason: 'DISPUTE_BUYER' };
  await refunds(stream(a, cancelled), {} as any, () => {});
  await refunds(stream(a, cancelled), {} as any, () => {});
  assert.equal(flw.refunds.length, 1);
  assert.equal(flw.refunds[0].amount, 1020);
});

test('a client cancel with no server reason is reverted, not refunded', async () => {
  const a = seed({ status: 'IN_PROGRESS' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await refunds(stream(a, { ...a, status: 'CANCELLED', lastUpdatedBy: 'buyer' }), {} as any, () => {});
  assert.equal(flw.refunds.length, 0);
  assert.equal(db.table('Agreement').get(AGREEMENT_ID)!.status, 'IN_PROGRESS');
});

test('no refund once the seller has been paid', async () => {
  const a = seed({ status: 'RELEASED' });
  db.seed('Payout', { id: 'p', agreementId: AGREEMENT_ID, status: 'SUCCESSFUL', amount: 1000 });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await refunds(stream(a, { ...a, status: 'CANCELLED', cancelReason: 'ADMIN' }), {} as any, () => {});
  assert.equal(flw.refunds.length, 0);
});

test('a forged payment gets no refund', async () => {
  const a = seed({ status: 'DISPUTED' }, { flutterwaveId: 'chg_fake' });
  const flw = installFlutterwave({ charges: {} });
  await refunds(stream(a, { ...a, status: 'CANCELLED', cancelReason: 'DISPUTE_BUYER' }), {} as any, () => {});
  assert.equal(flw.refunds.length, 0);
});

test('a refund timeout stays pending and is not resent', async () => {
  const a = seed({ status: 'DISPUTED' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  const real = globalThis.fetch;
  globalThis.fetch = (async (url: string, init?: RequestInit) => {
    if (String(url).endsWith('/refunds')) { flw.refunds.push({}); throw new Error('timeout'); }
    return real(url, init);
  }) as typeof fetch;
  const cancelled = { ...a, status: 'CANCELLED', cancelReason: 'DISPUTE_BUYER' };
  await refunds(stream(a, cancelled), {} as any, () => {});
  await refunds(stream(a, cancelled), {} as any, () => {});
  assert.equal(flw.refunds.length, 1);
  assert.equal(db.rows('Refund')[0].status, 'PENDING');
});
