import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { marshall } from '@aws-sdk/util-dynamodb';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';

// The bank transfer charge (rules.ts payoutSendCost / refundSendCost) is switched off here so these tests keep pinning
// the rules they are about. The charge itself is tested in amplify/tests/send-cost.test.ts.
process.env.PAYOUT_SEND_COST_NGN = '0';
process.env.REFUND_SEND_COST_NGN = '0';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();

const { handler: payouts } = await import('../functions/process-payouts/handler');
const { settlePayout } = await import('../functions/shared/payment-settlement');
const { sellerSplitPayout } = await import('../functions/shared/collaborator-payouts');
const { handler: refunds } = await import('../functions/process-refund/handler');

const AGREEMENT_ID = 'abcd1234-ffff';
const REF = 'abcd1234-ref';
const past = new Date(Date.now() - 60_000).toISOString();

const realCharge = { id: 'chg_1', status: 'succeeded', amount: 1250, currency: 'NGN', reference: REF, meta: { cleer_agreement_id: AGREEMENT_ID } };

function seed(agreement: Record<string, unknown> = {}, tx: Record<string, unknown> = {}) {
  db.tables.clear();
  const a = db.seed('Agreement', {
    id: AGREEMENT_ID, amount: 1000, currency: 'NGN', status: 'PROCESSING_RELEASE', releaseEligibleAt: past, senderId: 'buyer', recipientId: 'seller',
    initiatorRole: 'SENDER', initiatorId: 'buyer', participants: ['buyer', 'seller'], recipientAccountNumber: '0123456789', recipientBankCode: '058', disbursementType: 'ONE_TIME', ...agreement,
  });
  db.seed('Transaction', { id: 't1', agreementId: AGREEMENT_ID, reference: REF, flutterwaveId: 'chg_1', status: 'SUCCESSFUL', amount: 1250, owner: 'buyer', ...tx });
  db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Person', accountStatus: 'ACTIVE' });
  db.seed('User', { id: 'buyer', firstName: 'Buyer', lastName: 'Person', phoneNumber: '+234' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', accountName: 'Seller Person', userId: 'seller', currency: 'NGN' });
  return a;
}

const stream = (o: Record<string, unknown>, n: Record<string, unknown>) => { db.seed('Agreement', n); return ({ Records: [{ eventName: 'MODIFY', dynamodb: { SequenceNumber: '1', OldImage: marshall(o, { removeUndefinedValues: true }), NewImage: marshall(n, { removeUndefinedValues: true }) } }] }) as any; };

beforeEach(() => { db.tables.clear(); });

/** Moves refused payouts into the past, as if the wait before the next attempt were over. */
const waitOutRetry = () => { for (const p of db.rows('Payout')) if (p.status === 'FAILED') db.seed('Payout', { ...p, createdAt: new Date(Date.now() - 2 * 3_600_000).toISOString() }); };
const clearHold = () => db.seed('Agreement', { ...db.table('Agreement').get(AGREEMENT_ID)!, payoutHold: false, payoutHoldReason: null });

test('a genuinely funded release pays the seller exactly once', async () => {
  seed();
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  await payouts({});
  assert.equal(flw.transfers.length, 1);
  assert.equal(flw.transfers[0].payment_instruction.amount.value, 1000);
  assert.equal(db.rows('Payout').length, 1);
});

test('a carrier price the seller entered for a parcel abroad is paid to them with the item, not back to the buyer', async () => {
  seed({ deliveryFee: 300, deliveryFeeState: 'SELLER_SHIPS', activeShipmentId: 's1' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  assert.equal(flw.transfers.length, 1);
  assert.equal(flw.transfers[0].payment_instruction.amount.value, 1000, 'item 700 + the 300 the seller paid the carrier');
  assert.equal(db.rows('Refund').length, 0);
});

test('a carrier price the seller entered but never shipped with goes back to the buyer, not to the seller', async () => {
  seed({ deliveryFee: 300, deliveryFeeState: 'SELLER_SHIPS' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  await payouts({});
  assert.ok(flw.refunds.length >= 1, 'the unspent delivery fee goes back to the buyer');
  assert.ok(flw.transfers.every(t => t.payment_instruction.amount.value <= 700), 'the seller never gets the unspent fee');
});

test('a deal the seller cancelled, with a carrier price the seller entered but never used, refunds everything paid', async () => {
  const { refundBreakdown, deliverySpentOf } = await import('../functions/shared/rules');
  const a = { amount: 1000, deliveryFee: 300, deliveryFeeState: 'SELLER_SHIPS' };
  assert.equal(deliverySpentOf(a), 0);
  const r = refundBreakdown({ paid: 1000, gatewayFee: 20, reason: 'SELLER_CANCEL', deliverySpent: deliverySpentOf(a) });
  assert.equal(r.refund, 1000, 'everything paid: none of the 300 carrier price is kept, and the seller cancelled so the fee goes back too');
  assert.equal(r.deliveryKept, 0);
  assert.equal(r.feeKept, 0);
  assert.equal(r.recoverFromSeller, 0);
});

/** Two ₦500 milestones; the first transfer for m1 is refused, then m2 is paid, then m1 is retried. */
async function twoMilestonesWithOneRefusal(recovery: Record<string, unknown>) {
  const a = seed({ status: 'IN_PROGRESS', disbursementType: 'MILESTONE' });
  db.seed('FeeRecovery', { id: 'fee1', sellerId: 'seller', amount: 100, ...recovery });
  for (const id of ['m1', 'm2']) db.seed('Milestone', {
    id, agreementId: AGREEMENT_ID, amount: 500, status: 'PROCESSING_RELEASE', releaseEligibleAt: past,
    participants: ['buyer', 'seller'], agreement: async () => ({ data: a }),
  });
  let first = true;
  const flw = installFlutterwave({ charges: { chg_1: realCharge }, transferResponse: () => {
    if (first) { first = false; return new Response(JSON.stringify({ status: 'failed' }), { status: 400 }); }
    return new Response(JSON.stringify({ status: 'success', data: { id: 'trf' } }), { status: 200 });
  } });
  await payouts({}); waitOutRetry(); await payouts({}); await payouts({});
  return flw;
}

test('two milestones are paid in full when the seller has an open row from an earlier deal, across retries and repeat sweeps', async () => {
  const flw = await twoMilestonesWithOneRefusal({ status: 'OPEN' });
  assert.deepEqual(flw.transfers.map(t => t.payment_instruction.amount.value), [500, 500, 500]);
  assert.deepEqual(db.rows('FeeRecovery').map((r: any) => [r.id, r.status, r.amount, r.recoveredOnPayoutId]), [['fee1', 'OPEN', 100, undefined]]);
  assert.equal(db.rows('Payout').filter(p => p.status === 'PENDING').reduce((sum, p) => sum + p.amount, 0), 1000);
});

test('a deduction one milestone recorded before the rule changed stays on that milestone across retries, and off the other', async () => {
  const flw = await twoMilestonesWithOneRefusal({ status: 'RECOVERED', recoveredOnAgreementId: AGREEMENT_ID, recoveredOnPayoutId: 'MILESTONE:m1' });
  assert.deepEqual(flw.transfers.map(t => t.payment_instruction.amount.value), [400, 500, 400]);
  assert.deepEqual(db.rows('FeeRecovery').map((r: any) => [r.id, r.status, r.amount, r.recoveredOnPayoutId]), [['fee1', 'RECOVERED', 100, 'MILESTONE:m1']]);
  assert.equal(db.rows('Payout').filter(p => p.status === 'PENDING').reduce((sum, p) => sum + p.amount, 0), 900);
});

test('a seller with an open row from an earlier deal is paid the agreed amount less only their fee share', async () => {
  seed({ feeBearer: 'RECIPIENT' });
  db.seed('FeeRecovery', { id: 'fee1', sellerId: 'seller', amount: 890, status: 'OPEN' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  // ₦1,000 less the ₦250 seller fee. Nothing of the ₦890 is taken, and no remainder row is made.
  assert.equal(flw.transfers.length, 1);
  assert.equal(flw.transfers[0].payment_instruction.amount.value, 750);
  assert.deepEqual(db.rows('FeeRecovery').map((r: any) => [r.id, r.status, r.amount, r.recoveredOnPayoutId]), [['fee1', 'OPEN', 890, undefined]]);
});

test('a deduction this payout recorded before the rule changed comes off after the seller fee share', async () => {
  seed({ feeBearer: 'RECIPIENT' });
  db.seed('FeeRecovery', { id: 'fee1', sellerId: 'seller', amount: 100, status: 'RECOVERED', recoveredOnAgreementId: AGREEMENT_ID, recoveredOnPayoutId: `AGREEMENT:${AGREEMENT_ID}` });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  // ₦1,000 less the ₦250 seller fee, less the ₦100 already recorded against this payout.
  assert.equal(flw.transfers[0].payment_instruction.amount.value, 650);
  assert.deepEqual(db.rows('FeeRecovery').map((r: any) => [r.id, r.status, r.amount]), [['fee1', 'RECOVERED', 100]]);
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
  assert.equal(flw.transfers.length, 1, 'a refused transfer is not sent again five minutes later');
  waitOutRetry();
  await payouts({});
  assert.equal(flw.transfers.length, 2);
  assert.notEqual(flw.transfers[0].reference, flw.transfers[1].reference);
});

test('a buyer-wins refund returns the charge less the payment fee once, and the seller owes nothing', async () => {
  const a = seed({ status: 'DISPUTED' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  const cancelled = { ...a, status: 'CANCELLED', cancelReason: 'DISPUTE_BUYER' };
  await refunds(stream(a, cancelled), {} as any, () => {});
  await refunds(stream(a, cancelled), {} as any, () => {});
  assert.equal(flw.refunds.length, 1);
  assert.equal(flw.refunds[0].amount, 1000, 'charged 1,250 less the 250 fee');
  assert.equal(db.rows('FeeRecovery').length, 0);
  assert.equal(db.rows('Refund')[0].feeKept, 250);
  assert.equal(db.rows('Refund')[0].feeRefunded, false);
});

test('a paid order that sold out is refunded less the payment fee once, and the shop owes nothing', async () => {
  const a = seed({ status: 'AWAITING_FUNDING' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  const cancelled = { ...a, status: 'CANCELLED', cancelReason: 'STOCK_UNAVAILABLE' };
  db.seed('Agreement', cancelled);
  await refunds(stream(a, cancelled), {} as any, () => {});
  await refunds(stream(a, cancelled), {} as any, () => {});
  assert.equal(flw.refunds.length, 1);
  assert.equal(flw.refunds[0].amount, 1000, 'charged 1,250 less the 250 fee');
  assert.equal(db.rows('FeeRecovery').length, 0);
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
  // `adminFeeToBuyer` / `adminRecoverFee` are ignored now: staff can no longer hand the fee back or put it on the seller.
  const requested = { ...a, cancelReason: 'ADMIN', adminFeeToBuyer: true, adminRecoverFee: true, refundRequestedAt: new Date().toISOString() };
  await refunds(stream(a, requested), {} as any, () => {});
  await refunds(stream(a, requested), {} as any, () => {});
  assert.equal(flw.refunds.length, 1); assert.equal(flw.refunds[0].amount, 1000, 'charged 1,250 less the 250 fee');
  assert.equal(db.rows('FeeRecovery').length, 0);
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
  assert.deepEqual(result.amounts.map(p => p.amount), [562.5, 187.5]);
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
  waitOutRetry();
  await payouts({});
  await payouts({}); // An unconfirmed retry never sends twice.
  assert.equal(flw.transfers.length, 3);
  await confirm('partner');
  await payouts({});
  assert.equal(db.rows('Agreement')[0].status, 'PROCESSING_RELEASE');
  await confirm('backup');
  await payouts({});
  assert.equal(db.rows('Agreement')[0].status, 'RELEASED');
  assert.deepEqual(flw.transfers.map(t => t.payment_instruction.amount.value), [412.5, 187.5, 187.5, 150]);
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

test('a transfer with no clear answer opens one staff case at once and tells the seller', async () => {
  seed();
  const flw = installFlutterwave({ charges: { chg_1: realCharge }, transferResponse: () => new Response('oops', { status: 502 }) });
  await payouts({});
  await payouts({});
  assert.equal(flw.transfers.length, 1);
  const cases = db.rows('ExceptionCase');
  assert.equal(cases.length, 1);
  assert.match(cases[0].summary, /outcome unknown/);
  assert.equal(db.rows('Activity').filter(r => r.userId === 'seller' && r.heading === 'Payout being confirmed').length, 1);
});

test('a sent transfer whose id could not be saved is found by its reference and settled, never sent again', async () => {
  seed();
  const flw = installFlutterwave({ charges: { chg_1: realCharge }, transferResponse: () => new Response(JSON.stringify({ status: 'success', data: { id: 'trf_9' } }), { status: 200 }) });
  // The provider takes the transfer, then saving its id fails.
  const shared = (globalThis as any).__fakeClient, models = shared.models;
  shared.models = new Proxy({}, { get: (_t, name: string) => name !== 'Payout' ? models[name]
    : new Proxy(models[name], { get: (t: any, prop: string) => prop !== 'update' ? t[prop]
      : async (input: any) => input.flutterwaveId ? { data: null, errors: [{ errorType: 'Throttled' }] } : t.update(input) }) });
  try { await payouts({}); } finally { shared.models = models; }
  assert.equal(flw.transfers.length, 1);
  const sent = db.rows('Payout')[0];
  assert.equal(sent.status, 'PENDING'); assert.equal(sent.flutterwaveId, undefined);
  assert.equal(db.rows('Activity').filter(r => r.userId === 'seller' && r.heading === 'Payout sent').length, 1, 'the seller is still told it was sent');
  // Later sweeps: the provider has it under the payout's reference.
  db.seed('Payout', { ...sent, createdAt: new Date(Date.now() - 5 * 60_000).toISOString() });
  flw.transferRecords.trf_9 = { id: 'trf_9', reference: sent.reference, amount: sent.amount, destination_currency: 'NGN', status: 'SUCCESSFUL' };
  await payouts({});
  await payouts({});
  assert.equal(flw.transfers.length, 1, 'never sent a second time');
  assert.equal(db.rows('Payout')[0].flutterwaveId, 'trf_9');
  assert.equal(db.rows('Payout')[0].status, 'SUCCESSFUL');
  assert.equal(db.table('Agreement').get(AGREEMENT_ID)!.status, 'RELEASED');
});

test('a payout the provider has no record of stays pending and is not sent again', async () => {
  seed();
  const flw = installFlutterwave({ charges: { chg_1: realCharge }, transferResponse: () => new Response('oops', { status: 502 }) });
  await payouts({});
  db.seed('Payout', { ...db.rows('Payout')[0], createdAt: new Date(Date.now() - 5 * 60_000).toISOString() });
  await payouts({});
  assert.equal(flw.transfers.length, 1);
  assert.equal(db.rows('Payout')[0].status, 'PENDING');
});

test('an approved insurance payout with an unclear answer is sent once, then found by its reference', async () => {
  db.tables.clear();
  db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Person', accountStatus: 'ACTIVE' });
  db.seed('Payout', { id: 'INSURE-a1', reference: 'INSURE-a1', agreementId: 'INSURANCE', payeeId: 'seller', participants: ['seller'], amount: 5000, fee: 0, currency: 'NGN',
    status: 'PENDING', recipientAccountNumber: '0123456789', recipientBankCode: '058', lastUpdatedBy: 'staff-1|courier-ref:GIG-77', createdAt: new Date().toISOString() });
  const flw = installFlutterwave({ transferResponse: () => new Response('oops', { status: 502 }) });
  await payouts({});
  await payouts({});
  await payouts({});
  assert.equal(flw.transfers.length, 1, 'not sent again every run');
  assert.equal(db.rows('Payout')[0].status, 'PENDING');
  assert.equal(db.rows('Payout')[0].lastUpdatedBy, 'staff-1|courier-ref:GIG-77', 'the courier reference kept with it is untouched');
  db.seed('Payout', { ...db.rows('Payout')[0], createdAt: new Date(Date.now() - 5 * 60_000).toISOString() });
  flw.transferRecords.trf_ins = { id: 'trf_ins', reference: 'INSURE-a1', amount: 5000, destination_currency: 'NGN', status: 'SUCCESSFUL' };
  await payouts({});
  assert.equal(flw.transfers.length, 1);
  assert.equal(db.rows('Payout')[0].flutterwaveId, 'trf_ins');
  assert.equal(db.rows('Payout')[0].status, 'SUCCESSFUL');
});

test('an approved insurance payout whose answer carries no id is not sent again', async () => {
  db.tables.clear();
  db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Person', accountStatus: 'ACTIVE' });
  db.seed('Payout', { id: 'INSURE-a2', reference: 'INSURE-a2', agreementId: 'INSURANCE', payeeId: 'seller', participants: ['seller'], amount: 5000, fee: 0, currency: 'NGN',
    status: 'PENDING', recipientAccountNumber: '0123456789', recipientBankCode: '058', createdAt: new Date().toISOString() });
  const flw = installFlutterwave({ transferResponse: () => new Response(JSON.stringify({ status: 'success', data: {} }), { status: 200 }) });
  await payouts({});
  await payouts({});
  assert.equal(flw.transfers.length, 1);
});

test('an insurance payout the bank refuses opens a staff case and tells the seller, since nothing retries it', async () => {
  db.tables.clear();
  db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Person', accountStatus: 'ACTIVE' });
  db.seed('Payout', { id: 'INSURE-a3', reference: 'INSURE-a3', agreementId: 'INSURANCE', payeeId: 'seller', participants: ['seller'], amount: 5000, fee: 0, currency: 'NGN',
    status: 'PENDING', recipientAccountNumber: '0123456789', recipientBankCode: '058', createdAt: new Date().toISOString() });
  installFlutterwave({ transferResponse: () => new Response(JSON.stringify({ status: 'failed', message: 'bad account' }), { status: 400 }) });
  await payouts({});
  await payouts({});
  assert.equal(db.rows('Payout')[0].status, 'FAILED');
  assert.deepEqual(db.rows('ExceptionCase').map(c => [c.id, c.agreementId]), [['PAYOUT-FAILED-INSURE-a3', 'a3']]);
  assert.equal(db.rows('Activity').filter(a => a.userId === 'seller' && a.heading === 'Insurance payout delayed').length, 1);
});

test('a payout a safety rule stops is held and told as a safety hold with its reason, not as a bank failure', async () => {
  seed();
  db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Person', accountStatus: 'FROZEN' });
  installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  const a = db.table('Agreement').get(AGREEMENT_ID)!;
  assert.deepEqual([a.payoutHold, a.payoutHoldReason], [true, 'SAFETY_HOLD:SELLER_FROZEN']);
  assert.match(db.rows('ExceptionCase')[0].summary, /^Safety hold, not a bank failure: SELLER_FROZEN/);
  assert.doesNotMatch(db.rows('ExceptionCase')[0].suggestedAction, /Check the bank/);
  const told = db.rows('Activity').filter(r => r.userId === 'seller');
  assert.deepEqual(told.map(r => r.heading), ['Your payout is on hold']);
  assert.match(told[0].supportingText, /Your Cleer account is on hold/);
});

test('a payment check that stops a payout is a safety hold too, not a failed transfer', async () => {
  seed();
  installFlutterwave({ charges: {} });
  await payouts({});
  const a = db.table('Agreement').get(AGREEMENT_ID)!;
  assert.match(a.payoutHoldReason, /^SAFETY_HOLD:/);
  assert.equal(db.rows('Activity').filter(r => r.heading === 'Your payout didn’t reach your bank').length, 0);
});

test('a bank name that does not match is told as a hold, not as money that failed to arrive', async () => {
  seed();
  installFlutterwave({ charges: { chg_1: realCharge }, accountName: 'Somebody Else' });
  await payouts({});
  assert.deepEqual(db.rows('Activity').filter(r => r.userId === 'seller').map(r => r.heading), ['Your payout is on hold']);
});

test('payouts paused by the account lock say so, not that a new bank is waiting', async () => {
  seed();
  db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Person', accountStatus: 'ACTIVE', firstPayoutHoldUntil: new Date(Date.now() + 30 * 86_400_000).toISOString() });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  assert.equal(flw.transfers.length, 0);
  assert.deepEqual(db.rows('Activity').filter(r => r.userId === 'seller').map(r => r.heading), ['Payout paused: account locked']);
});

function seedPaidMilestone(agreement: Record<string, unknown>) {
  const a = seed({ disbursementType: 'MILESTONES', ...agreement });
  db.seed('Milestone', { id: 'm1', agreementId: AGREEMENT_ID, amount: 500, status: 'RELEASED', order: 0 });
  db.seed('Milestone', { id: 'm2', agreementId: AGREEMENT_ID, amount: 500, status: 'IN_PROGRESS', order: 1 });
  db.seed('Payout', { id: 'MLS-m1', agreementId: AGREEMENT_ID, milestoneId: 'm1', amount: 490, currency: 'NGN', status: 'SUCCESSFUL' });
  return a;
}

test('a dispute decided for the seller after one milestone was paid pays only what is left', async () => {
  seedPaidMilestone({ statusReason: 'DISPUTE:RELEASE_SELLER' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  assert.deepEqual(flw.transfers.map(t => t.payment_instruction.amount.value), [500]);
  assert.equal(flw.refunds.length, 0);
  assert.notEqual(db.table('Agreement').get(AGREEMENT_ID)!.payoutHold, true);
});

test('a split decided after one milestone was paid divides only what is left', async () => {
  seedPaidMilestone({ statusReason: 'SPLIT:50' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  assert.deepEqual(flw.refunds.map(r => r.amount), [250]);
  assert.deepEqual(flw.transfers.map(t => t.payment_instruction.amount.value), [250]);
});

test('a milestone payout still in flight makes the decision wait', async () => {
  seedPaidMilestone({ statusReason: 'SPLIT:50' });
  db.seed('Payout', { ...db.table('Payout').get('MLS-m1')!, status: 'PENDING' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  assert.equal(flw.transfers.length + flw.refunds.length, 0);
});

/** Makes the provider answer refund requests with the given outcome until told otherwise. */
function refundsAnswer(flw: { refunds: any[] }, outcome: () => 'refuse' | 'timeout' | 'accept') {
  const real = globalThis.fetch;
  globalThis.fetch = (async (url: string, init?: RequestInit) => {
    if (!String(url).endsWith('/refunds')) return real(url, init);
    const o = outcome();
    if (o === 'accept') return real(url, init);
    flw.refunds.push(JSON.parse(String(init?.body)));
    if (o === 'timeout') throw new Error('timeout');
    return new Response(JSON.stringify({ status: 'failed' }), { status: 400 });
  }) as typeof fetch;
}

test('a refused split refund holds the seller share, and Retry payout sends the refund again first', async () => {
  seed({ statusReason: 'SPLIT:50' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  let outcome: 'refuse' | 'accept' = 'refuse';
  refundsAnswer(flw, () => outcome);
  await payouts({});
  assert.equal(flw.transfers.length, 0, 'the seller is not paid while the buyer has nothing');
  assert.equal(db.rows('Refund')[0].status, 'FAILED');
  assert.equal(db.table('Agreement').get(AGREEMENT_ID)!.payoutHold, true);
  assert.notEqual(db.table('Agreement').get(AGREEMENT_ID)!.splitRefundDone, true);
  outcome = 'accept';
  clearHold();
  await payouts({});
  assert.deepEqual(flw.refunds.map(r => r.amount), [500, 500]);
  assert.equal(new Set(db.rows('Refund').map(r => r.id)).size, 2);
  assert.deepEqual(flw.transfers.map(t => t.payment_instruction.amount.value), [500]);
  assert.equal(db.table('Agreement').get(AGREEMENT_ID)!.splitRefundDone, true);
});

test('a parcel sent back (trip back): the seller is paid the trip back, the buyer refunded the rest, once', async () => {
  seed({ statusReason: 'TRIPBACK:20000' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  refundsAnswer(flw, () => 'accept');
  await payouts({});
  await payouts({});
  assert.deepEqual(flw.refunds.map(r => r.amount), [800], 'the buyer gets the item price less the trip back');
  assert.deepEqual(flw.transfers.map(t => t.payment_instruction.amount.value), [200], 'the seller gets the trip back only');
  assert.equal(db.table('Agreement').get(AGREEMENT_ID)!.splitRefundDone, true);
});

test('a split refund with no answer keeps the seller share back even after Retry payout', async () => {
  seed({ statusReason: 'SPLIT:50' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  refundsAnswer(flw, () => 'timeout');
  await payouts({});
  clearHold();
  await payouts({});
  assert.equal(flw.refunds.length, 1, 'never sent twice');
  assert.equal(flw.transfers.length, 0);
  assert.equal(db.table('Agreement').get(AGREEMENT_ID)!.payoutHold, true);
  // The provider confirms the refund: the seller's share can now go.
  db.seed('Refund', { ...db.rows('Refund')[0], status: 'SUCCESSFUL', flutterwaveRefundId: 'rfd_9' });
  clearHold();
  await payouts({});
  assert.deepEqual(flw.transfers.map(t => t.payment_instruction.amount.value), [500]);
});

test('courier charges kept from the buyer are not handed back when the payout is delayed to a later sweep', async () => {
  seed({ statusReason: 'SPLIT:50', deliveryChargesBuyer: 1500 });
  db.seed('User', { ...db.table('User').get('seller')!, firstPayoutHoldUntil: new Date(Date.now() + 3_600_000).toISOString() });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  await payouts({});
  assert.equal(flw.transfers.length, 0);
  db.seed('User', { ...db.table('User').get('seller')!, firstPayoutHoldUntil: null });
  await payouts({});
  await payouts({});
  assert.equal(flw.refunds.length, 0, 'the 500 owed to the buyer was kept against the 1,500 they owe');
  assert.deepEqual(flw.transfers.map(t => t.payment_instruction.amount.value), [500]);
  assert.equal(db.table('Agreement').get(AGREEMENT_ID)!.deliveryChargesTaken, 1500);
  // No debts: the 1,000 the deal could not cover is not carried to a later payout. Staff are told once, across both sweeps.
  assert.equal(db.rows('FeeRecovery').length, 0);
  assert.deepEqual(db.rows('ExceptionCase').filter(c => c.kind === 'FEE_RECOVERY').map(c => [c.id, c.status, c.userId, c.agreementId, c.summary]),
    [[`DCB-${AGREEMENT_ID}`, 'OPEN', 'buyer', AGREEMENT_ID, 'Courier charge of ₦1,000 on the buyer was not covered by this deal']]);
});

test('a buyer refund that could not be reserved is retried for the same amount, charges kept once', async () => {
  seed({ statusReason: 'SPLIT:50', deliveryChargesBuyer: 200 });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  let outcome: 'refuse' | 'accept' = 'refuse';
  refundsAnswer(flw, () => outcome);
  await payouts({});
  outcome = 'accept';
  clearHold();
  await payouts({});
  assert.deepEqual(flw.refunds.map(r => r.amount), [300, 300]);
  assert.equal(db.table('Agreement').get(AGREEMENT_ID)!.deliveryChargesTaken, 200);
  assert.equal(db.rows('FeeRecovery').length, 0);
});

test('a refund that cannot start reaches the staff queue and the buyer is told, once', async () => {
  const a = seed({ status: 'RELEASED' });
  db.seed('Payout', { id: 'p', agreementId: AGREEMENT_ID, status: 'SUCCESSFUL', amount: 1000 });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  const cancelled = { ...a, status: 'CANCELLED', cancelReason: 'ADMIN' };
  await refunds(stream(a, cancelled), {} as any, () => {});
  await refunds(stream(a, cancelled), {} as any, () => {});
  assert.equal(flw.refunds.length, 0);
  assert.deepEqual(db.rows('ExceptionCase').map(c => c.summary), ['Refund not started: SELLER_ALREADY_PAID']);
  assert.deepEqual(db.rows('Activity').map(r => [r.userId, r.heading]), [['buyer', 'Refund being checked']]);
});

test('a refund the money rules will not reserve reaches the staff queue and the buyer is told, once, with no retry', async () => {
  const a = seed({ status: 'DISPUTED' });
  // An earlier refund already covers part of the charge in another currency: the reservation refuses to add to it.
  db.seed('Refund', { id: 'old', agreementId: AGREEMENT_ID, amount: 10, currency: 'USD', status: 'FAILED' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  const cancelled = { ...a, status: 'CANCELLED', cancelReason: 'DISPUTE_BUYER' };
  const first: any = await refunds(stream(a, cancelled), {} as any, () => {});
  await refunds(stream(a, cancelled), {} as any, () => {});
  assert.deepEqual(first.batchItemFailures, [], 'a refusal that will not change is not retried');
  assert.equal(flw.refunds.length, 0);
  assert.deepEqual(db.rows('ExceptionCase').map(c => [c.id, c.severity]), [[`REFUND-BLOCKED-${AGREEMENT_ID}-CURRENCY_MISMATCH`, 'HIGH']]);
  assert.deepEqual(db.rows('Activity').map(r => [r.userId, r.heading]), [['buyer', 'Refund being checked']]);
});

test('a reservation that only lost a race is retried, with no staff case', async () => {
  const a = seed({ status: 'DISPUTED' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  const client: any = (globalThis as any).__fakeClient, commit = client.outflowStore.commit;
  client.outflowStore.commit = async () => false;
  try {
    const out: any = await refunds(stream(a, { ...a, status: 'CANCELLED', cancelReason: 'DISPUTE_BUYER' }), {} as any, () => {});
    assert.deepEqual(out.batchItemFailures, [{ itemIdentifier: '1' }]);
  } finally { client.outflowStore.commit = commit; }
  assert.equal(flw.refunds.length, 0);
  assert.equal(db.rows('ExceptionCase').length, 0);
});

test('a refund refused outright tells the buyer it is delayed', async () => {
  const a = seed({ status: 'DISPUTED' });
  const flw = installFlutterwave({ charges: { chg_1: realCharge } });
  refundsAnswer(flw, () => 'refuse');
  await refunds(stream(a, { ...a, status: 'CANCELLED', cancelReason: 'DISPUTE_BUYER' }), {} as any, () => {});
  assert.equal(db.rows('Refund')[0].status, 'FAILED');
  assert.deepEqual(db.rows('Activity').map(r => [r.userId, r.heading]), [['buyer', 'Refund delayed']]);
});

test('a paid, cancelled deal with no refund row yet tells the buyer a refund is due, and nobody else', async () => {
  const { cancelAction } = await import('../functions/shared/cancel');
  seed({ status: 'CANCELLED', cancelReason: 'SELLER_NO_DELIVERY' });
  const status = async (sub: string) => (await cancelAction(db.client(), sub, 'refundStatus', { agreementId: AGREEMENT_ID }) as any).refundDue;
  assert.equal(await status('buyer'), true);
  assert.equal(await status('seller'), false);
  db.seed('Refund', { id: 'r', agreementId: AGREEMENT_ID, amount: 1250, status: 'PENDING' });
  assert.equal(await status('buyer'), false, 'the refund row itself is shown instead');
  db.tables.clear();
  seed({ status: 'CANCELLED', cancelReason: 'UNPAID' }, { status: 'FAILED' });
  assert.equal(await status('buyer'), false, 'nothing was paid');
  // A refund that could not start is not promised: the buyer is told it is being checked until staff close the case.
  seed({ status: 'CANCELLED', cancelReason: 'ADMIN' });
  const answer = async () => { const r: any = await cancelAction(db.client(), 'buyer', 'refundStatus', { agreementId: AGREEMENT_ID }); return [r.refundDue, r.refundChecking]; };
  db.seed('ExceptionCase', { id: `REFUND-BLOCKED-${AGREEMENT_ID}-SELLER_ALREADY_PAID`, agreementId: AGREEMENT_ID, status: 'OPEN' });
  assert.deepEqual(await answer(), [false, true]);
  db.seed('ExceptionCase', { id: `REFUND-BLOCKED-${AGREEMENT_ID}-SELLER_ALREADY_PAID`, agreementId: AGREEMENT_ID, status: 'RESOLVED' });
  assert.deepEqual(await answer(), [false, false], 'staff recorded that no refund is due');
  // Courier charges the buyer owes use up everything that would go back: nothing is promised.
  seed({ status: 'CANCELLED', cancelReason: 'SELLER_NO_DELIVERY', deliveryChargesBuyer: 5000 });
  assert.deepEqual(await answer(), [false, false]);
});
