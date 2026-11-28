import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { marshall } from '@aws-sdk/util-dynamodb';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();

const { handler: payouts } = await import('../functions/process-payouts/handler');
const { settlePayout } = await import('../functions/shared/payment-settlement');
const { sellerSplitPayout } = await import('../functions/shared/collaborator-payouts');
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
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', accountName: 'Seller Person', userId: 'seller', currency: 'NGN' });
  return a;
}

const stream = (o: Record<string, unknown>, n: Record<string, unknown>) => { db.seed('Agreement', n); return ({ Records: [{ eventName: 'MODIFY', dynamodb: { SequenceNumber: '1', OldImage: marshall(o, { removeUndefinedValues: true }), NewImage: marshall(n, { removeUndefinedValues: true }) } }] }) as any; };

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

test('a paid order that sold out gets a full refund once', async () => {
  const a = seed({ status: 'AWAITING_FUNDING' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  const cancelled = { ...a, status: 'CANCELLED', cancelReason: 'STOCK_UNAVAILABLE' };
  db.seed('Agreement', cancelled);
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
  const out: any = await refunds(stream(a, { ...a, status: 'CANCELLED', cancelReason: 'DISPUTE_BUYER' }), {} as any, () => {});
  assert.deepEqual(out.batchItemFailures, [{ itemIdentifier: '1' }], 'only this record is retried');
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

test('simultaneous payout sweeps make one provider request and never hold an already claimed payout', async () => {
  seed(); const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await Promise.all([payouts({}), payouts({})]);
  await payouts({});
  assert.equal(flw.transfers.length, 1);
  assert.notEqual(db.rows('Agreement')[0].payoutHold, true);
});

test('finance can request a late-payment refund on an already cancelled agreement', async () => {
  const a = seed({ status: 'CANCELLED', cancelReason: 'PAY_EXPIRED' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  const requested = { ...a, cancelReason: 'ADMIN', adminFeeToBuyer: true, refundRequestedAt: new Date().toISOString() };
  await refunds(stream(a, requested), {} as any, () => {});
  await refunds(stream(a, requested), {} as any, () => {});
  assert.equal(flw.refunds.length, 1); assert.equal(flw.refunds[0].amount, 1020);
});

function seedCollaborator(id: string, name: string, number: string) {
  const phoneNumber = '+23480' + number.slice(-8);
  db.seed('User', { id, phoneNumber, isPhoneVerified: true, kycTier: 'NIN', firstName: name, lastName: 'Person',
    legalFirstName: name, legalLastName: 'Person', accountStatus: 'ACTIVE' });
  db.seed('PayoutDestination', { accountNumber: number, bankCode: '058', accountName: `${name} Person`, userId: id, currency: 'NGN' });
  return phoneNumber;
}

test('only a reauthenticated seller can save or remove a verified collaborator and their share', async () => {
  seed({ status: 'IN_PROGRESS', feeBearer: 'RECIPIENT' });
  const phone = seedCollaborator('partner', 'Amaka', '1111111111');
  const client = db.client();
  const input = { agreementId: AGREEMENT_ID, phone, expectedName: 'Amaka P.', percent: 25, password: 'valid' };
  const authenticate = async (sub: string, password: unknown) => {
    assert.equal(sub, 'seller');
    if (password !== 'valid') throw new Error('bad password');
  };
  await assert.rejects(sellerSplitPayout(client, 'buyer', input, 'saveSplitPayee', authenticate), /Only the seller/);
  await assert.rejects(sellerSplitPayout(client, 'seller', { ...input, password: '' }, 'saveSplitPayee', authenticate), /bad password/);
  await assert.rejects(sellerSplitPayout(client, 'seller', { ...input, expectedName: 'Ngozi P.' }, 'saveSplitPayee', authenticate), /PAYEE_CHANGED/);
  await assert.rejects(sellerSplitPayout(client, 'seller', { ...input, percent: 1 }, 'saveSplitPayee', authenticate), /SHARE_TOO_SMALL/);
  assert.equal(db.rows('Agreement')[0].collaboratorPayoutPlan, undefined);
  const result = await sellerSplitPayout(client, 'seller', input, 'saveSplitPayee', authenticate);
  assert.deepEqual(result.amounts.map(p => p.amount), [735, 245]);
  await sellerSplitPayout(client, 'seller', { ...input, payeeId: 'partner' }, 'removeSplitPayee', authenticate);
  assert.equal(db.rows('Agreement')[0].collaboratorPayoutPlan, null);

  db.seed('Agreement', { ...db.rows('Agreement')[0], status: 'PROCESSING_RELEASE' });
  await assert.rejects(sellerSplitPayout(client, 'seller', input, 'saveSplitPayee', authenticate), /SPLIT_LOCKED/);
});

test('split payout retries one bank transfer at a time and settles only when every share is paid', async () => {
  const partner = { id: 'partner', name: 'Amaka P.', percent: 25 };
  const second = { id: 'backup', name: 'Ngozi P.', percent: 20 };
  seed({ feeBearer: 'RECIPIENT', collaboratorPayoutPlan: JSON.stringify([partner, second]) });
  seedCollaborator('partner', 'Amaka', '1111111111');
  seedCollaborator('backup', 'Ngozi', '2222222222');
  const flw = installFlutterwave({ charges: { chg_1: realCharge }, transferResponse: () =>
    flw.transfers.length === 2
      ? new Response(JSON.stringify({ status: 'failed' }), { status: 400 })
      : new Response(JSON.stringify({ status: 'success', data: { id: `trf_${flw.transfers.length}` } })) });
  const provider = globalThis.fetch;
  globalThis.fetch = (async (url: string, init?: RequestInit) => {
    if (!String(url).includes('/banks/account-resolve')) return provider(url, init);
    const no = JSON.parse(String(init?.body)).account.number;
    const name = ({ '1111111111': 'Amaka Person', '2222222222': 'Ngozi Person' } as Record<string, string>)[no] ?? 'Seller Person';
    return new Response(JSON.stringify({ data: { account_name: name } }));
  }) as typeof fetch;
  await Promise.all([payouts({}), payouts({})]);
  assert.equal(flw.transfers.length, 1);
  const confirm = async (id: string) => settlePayout(db.client(), db.rows('Payout').find(p => p.payeeId === id && p.status === 'PENDING')!.id);
  await confirm('seller');
  assert.equal(db.rows('Agreement')[0].status, 'PROCESSING_RELEASE');
  await payouts({});
  await payouts({});
  await payouts({}); // An unconfirmed retry never sends twice.
  assert.equal(flw.transfers.length, 3);
  await confirm('partner');
  await payouts({});
  assert.equal(db.rows('Agreement')[0].status, 'PROCESSING_RELEASE');
  await confirm('backup');
  await payouts({});
  assert.equal(db.rows('Agreement')[0].status, 'RELEASED');
  assert.deepEqual(flw.transfers.map(t => t.payment_instruction.amount.value), [539, 245, 245, 196]);
  assert.equal(new Set(flw.transfers.map(t => t.reference)).size, 4);
  assert.deepEqual(db.rows('Payout').filter(p => p.payeeId === 'partner').at(-1)?.participants, ['partner']);
});

test('a buyer-seller dispute split continues to pay and refund under its own rules', async () => {
  seed({ statusReason: 'SPLIT:50', collaboratorPayoutPlan: JSON.stringify([{ id: 'partner', name: 'Amaka P.', percent: 25 }]) });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  assert.equal(flw.transfers[0].payment_instruction.amount.value, 500);
  assert.equal(flw.refunds[0].amount, 500);
  assert.equal(db.rows('Payout')[0].payeeId, undefined);
});

test('reviewed 30 percent booking deposit sends a 70 percent refund and pays the seller once', async () => {
  seed({ statusReason: 'SPLIT:30', bookingStartsAt: past, bookingNoShowPercent: 30 });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  await payouts({});
  assert.deepEqual(flw.refunds.map(r => r.amount), [700]);
  assert.deepEqual(flw.transfers.map(t => t.payment_instruction.amount.value), [300]);
  await settlePayout(db.client(), db.rows('Payout')[0].id);
  assert.equal(db.rows('Agreement')[0].status, 'RELEASED');
});
