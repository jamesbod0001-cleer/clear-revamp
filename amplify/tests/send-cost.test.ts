import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { marshall } from '@aws-sdk/util-dynamodb';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';

// Owner's rule: Cleer absorbs no fee. The bank's charge for sending money out is paid by whoever the money is sent
// to (the seller's payout; unused money going back to a buyer), the payment fee already spent stays out of every
// refund and nobody owes it afterwards (no debts, 8 Dec 2026), and every new payout bank waits 24 hours.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();

const { handler: payouts } = await import('../functions/process-payouts/handler');
const { handler: refunds } = await import('../functions/process-refund/handler');
const { cancelAction } = await import('../functions/shared/cancel');
const { RULES, FEE_POLICY, payoutSendCost, refundSendCost, refundSendCostOfSent, refundBreakdown, gatewayFeeFor } = await import('../functions/shared/rules');
const { feeShares, collectTotal } = await import('../functions/shared/level-perks');
const { committedPayouts } = await import('../functions/shared/funding-check');
const { holdForNewBank, newBankHoldEndsMs, newBankHoldAfterResetCheck, newBankWaitFor, recordHoldRelease, holdReleased, releaseStore, claimFirstBank, isFirstBank, NEW_BANK_HOLD_FROM_MS } = await import('../functions/shared/new-bank-hold');

const ID = 'abcd1234-ffff', REF = 'abcd1234-ref';
const past = new Date(Date.now() - 60_000).toISOString();
const charge = (amount: number) => ({ id: 'chg_1', status: 'succeeded', amount, currency: 'NGN', reference: REF, meta: { cleer_agreement_id: ID } });

/** A deal of `amount` the buyer paid for (with the Cleer fee on top), released and ready to pay out. */
function seed(amount = 10_000, agreement: Record<string, unknown> = {}) {
  db.tables.clear();
  const paid = amount + gatewayFeeFor(amount);
  const a = db.seed('Agreement', {
    id: ID, shortCode: 'AAAA-BBBB', amount, currency: 'NGN', status: 'PROCESSING_RELEASE', releaseEligibleAt: past, senderId: 'buyer', recipientId: 'seller', description: 'Logo design',
    initiatorRole: 'SENDER', initiatorId: 'buyer', participants: ['buyer', 'seller'], recipientAccountNumber: '0123456789', recipientBankCode: '058', disbursementType: 'ONE_TIME', ...agreement,
  });
  db.seed('Transaction', { id: 't1', agreementId: ID, reference: REF, flutterwaveId: 'chg_1', status: 'SUCCESSFUL', amount: paid, gatewayFee: gatewayFeeFor(amount), owner: 'buyer' });
  db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Person', accountStatus: 'ACTIVE' });
  db.seed('User', { id: 'buyer', firstName: 'Buyer', lastName: 'Person', phoneNumber: '+234' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', accountName: 'Seller Person', userId: 'seller', currency: 'NGN' });
  return { a, flw: installFlutterwave({ charges: { chg_1: charge(paid) } }) };
}
const sent = (flw: any) => flw.transfers.map((t: any) => t.payment_instruction.amount.value);
const stream = (o: Record<string, unknown>, n: Record<string, unknown>) => { db.seed('Agreement', n); return ({ Records: [{ eventName: 'MODIFY', dynamodb: { SequenceNumber: '1', OldImage: marshall(o, { removeUndefinedValues: true }), NewImage: marshall(n, { removeUndefinedValues: true }) } }] }) as any; };

beforeEach(() => {
  db.tables.clear();
  delete process.env.PAYOUT_SEND_COST_NGN;
  delete process.env.REFUND_SEND_COST_NGN;
});

// ---------------------------------------------------------------- 1 · the seller pays the bank's charge on a payout

test('the bank transfer charge follows the published tiers, by the amount actually sent', () => {
  assert.deepEqual(RULES.payouts.sendCost, { tiers: [{ upTo: 5_000, cost: 10 }, { upTo: 50_000, cost: 25 }], above: 50 });
  for (const [amount, cost] of [[0, 0], [-1, 0], [NaN, 0], [100, 10], [5_000, 10], [5_010, 10], [5_010.01, 25], [20_000, 25], [50_000, 25], [50_025, 25], [50_025.01, 50], [2_000_000, 50]]) {
    assert.equal(payoutSendCost(amount), cost, `payout of ${amount}`);
    assert.equal(refundSendCost(amount), cost, `refund of ${amount}`);
  }
  // Nobody pays a tier the transfer never reached: ₦5,005 is sent as ₦4,995, which the bank charges ₦10 for.
  assert.equal(5_005 - payoutSendCost(5_005), 4_995);
  // Read back from what was sent, the charge is the same one.
  // (Just above a tier edge the bank's own charge is the lower one; the higher is taken so Cleer is never short.)
  for (const amount of [100, 5_000, 5_010, 20_000, 50_025, 400_000]) assert.equal(refundSendCostOfSent(amount - refundSendCost(amount)), refundSendCost(amount), `${amount}`);
});

test('one env value replaces the tiers with a flat charge; a bad value falls back to the tiers', () => {
  process.env.PAYOUT_SEND_COST_NGN = '35';
  assert.deepEqual([payoutSendCost(1_000), payoutSendCost(20_000), payoutSendCost(900_000)], [35, 35, 35]);
  assert.equal(refundSendCost(20_000), 25, 'the payout value does not change what a refund costs');
  process.env.PAYOUT_SEND_COST_NGN = '0';
  assert.equal(payoutSendCost(20_000), 0);
  for (const bad of ['', '  ', 'abc', '-5', '5000']) { process.env.PAYOUT_SEND_COST_NGN = bad; assert.equal(payoutSendCost(20_000), 25, `"${bad}"`); }
  process.env.REFUND_SEND_COST_NGN = '50';
  assert.deepEqual([refundSendCost(2_500), refundSendCostOfSent(2_450)], [50, 50]);
});

test('a payout is the seller’s money less the bank transfer charge, which is recorded and shown to the seller', async () => {
  const { flw } = seed(10_000);
  await payouts({});
  await payouts({});
  assert.deepEqual(sent(flw), [9_975], '₦10,000 less the ₦25 charge for a transfer of that size');
  const [row] = db.rows('Payout');
  assert.deepEqual([row.amount, row.fee], [9_975, 25]);
  const notes = db.rows('Activity').filter(r => r.userId === 'seller' && r.heading === 'Payout sent');
  assert.deepEqual(notes.map(n => n.supportingText), ['₦9,975 sent to your bank account for Logo design. ₦25 bank transfer charge taken.']);
  assert.equal(db.rows('Activity').filter(r => r.userId === 'buyer' && /bank transfer charge/.test(r.supportingText)).length, 0, 'the buyer is not charged or told');
  // The charge left the held money with the transfer, so it counts as paid out when anything else is worked out.
  assert.equal(committedPayouts(db.rows('Payout') as any), 10_000);
});

test('Back-4: a payout with no transfer charge is still announced once, with what it was for and no charge line', async () => {
  seed(10_000);
  process.env.PAYOUT_SEND_COST_NGN = '0';
  await payouts({});
  await payouts({});
  const notes = db.rows('Activity').filter(r => r.userId === 'seller' && r.heading === 'Payout sent');
  assert.deepEqual(notes.map(n => n.supportingText), ['₦10,000 sent to your bank account for Logo design.']);
});

test('the charge comes after the seller’s fee share, and an open row from an earlier deal takes nothing', async () => {
  const { flw } = seed(10_000, { feeBearer: 'RECIPIENT' });
  db.seed('Transaction', { ...db.table('Transaction').get('t1')!, amount: 10_000 });
  db.seed('FeeRecovery', { id: 'fee1', sellerId: 'seller', amount: 300, status: 'OPEN' });
  const flw2 = installFlutterwave({ charges: { chg_1: charge(10_000) } });
  await payouts({});
  assert.deepEqual(sent(flw2), [10_000 - 400 - 25]);
  assert.deepEqual(sent(flw2), [9_575]);
  assert.equal(db.rows('Payout')[0].fee, 25);
  assert.equal(flw.transfers.length, 0);
  assert.deepEqual(db.rows('FeeRecovery').map(r => [r.id, r.status, r.amount, r.recoveredOnPayoutId]), [['fee1', 'OPEN', 300, undefined]]);
});

test('the charge comes after a deduction this payout recorded before the rule changed', async () => {
  seed(10_000, { feeBearer: 'RECIPIENT' });
  db.seed('Transaction', { ...db.table('Transaction').get('t1')!, amount: 10_000 });
  db.seed('FeeRecovery', { id: 'fee1', sellerId: 'seller', amount: 300, status: 'RECOVERED', recoveredOnAgreementId: ID, recoveredOnPayoutId: `AGREEMENT:${ID}` });
  const flw = installFlutterwave({ charges: { chg_1: charge(10_000) } });
  await payouts({});
  assert.deepEqual(sent(flw), [10_000 - 400 - 300 - 25]);
  assert.deepEqual(db.rows('FeeRecovery').map(r => [r.id, r.status, r.amount]), [['fee1', 'RECOVERED', 300]]);
});

test('the flat env charge is what is taken when it is set', async () => {
  process.env.PAYOUT_SEND_COST_NGN = '40';
  const { flw } = seed(3_000);
  await payouts({});
  assert.deepEqual(sent(flw), [2_960]);
  assert.equal(db.rows('Payout')[0].fee, 40);
});

test('a payout that does not cover the bank transfer charge is held for staff, never sent as ₦0', async () => {
  process.env.PAYOUT_SEND_COST_NGN = '150';
  const { flw } = seed(120);
  await payouts({});
  await payouts({});
  assert.equal(flw.transfers.length, 0);
  assert.equal(db.rows('Payout').length, 0);
  const a = db.table('Agreement').get(ID)!;
  assert.deepEqual([a.payoutHold, a.payoutHoldReason, a.status], [true, 'PAYOUT_FAILED', 'PROCESSING_RELEASE']);
  const cases = db.rows('ExceptionCase');
  assert.equal(cases.length, 1);
  assert.match(cases[0].summary, /^Payout too small to send: ₦120 is left after fees and money owed, and the bank transfer charge is ₦150\. Nothing was sent\./);
  assert.match(db.rows('Activity').find(r => r.userId === 'seller')!.supportingText, /does not cover the ₦150 bank transfer charge, so it was not sent\. Our team will contact you\. Your money is safe\./);
});

test('each stage of a staged deal carries the charge of its own transfer', async () => {
  const { a, flw } = seed(60_000, { status: 'IN_PROGRESS', disbursementType: 'MILESTONES' });
  for (const [id, amount] of [['m1', 4_000], ['m2', 56_000]] as const) db.seed('Milestone', {
    id, agreementId: ID, amount, status: 'PROCESSING_RELEASE', releaseEligibleAt: past, participants: ['buyer', 'seller'], agreement: async () => ({ data: a }),
  });
  await payouts({});
  assert.deepEqual(sent(flw).sort((x: number, y: number) => x - y), [3_990, 55_950], '₦10 on the small stage, ₦50 on the large one');
  assert.deepEqual(db.rows('Payout').map(p => p.fee).sort((x, y) => x - y), [10, 50]);
});

test('each share of a split payout carries the charge of its own transfer', async () => {
  const { settlePayout } = await import('../functions/shared/payment-settlement');
  const { flw } = seed(100_000, { collaboratorPayoutPlan: JSON.stringify([{ id: 'partner', name: 'Amaka P.', percent: 4 }]) });
  db.seed('User', { id: 'partner', phoneNumber: '+2348011111111', isPhoneVerified: true, kycTier: 'NIN', firstName: 'Amaka', lastName: 'Person', legalFirstName: 'Amaka', legalLastName: 'Person', accountStatus: 'ACTIVE' });
  db.seed('PayoutDestination', { accountNumber: '1111111111', bankCode: '058', accountName: 'Amaka Person', userId: 'partner', currency: 'NGN' });
  const provider = globalThis.fetch;
  globalThis.fetch = (async (url: string, init?: RequestInit) => {
    if (!String(url).includes('/banks/account-resolve')) return provider(url, init);
    const no = JSON.parse(String(init?.body)).account.number;
    return new Response(JSON.stringify({ data: { account_name: no === '1111111111' ? 'Amaka Person' : 'Seller Person' } }));
  }) as typeof fetch;
  await payouts({});
  await settlePayout(db.client(), db.rows('Payout').find(p => p.payeeId === 'seller')!.id);
  await payouts({});
  assert.deepEqual(sent(flw), [96_000 - 50, 4_000 - 10]);
  assert.equal(db.rows('Activity').filter(r => r.heading === 'Payout sent').map(r => r.userId).sort().join(), 'partner,seller', 'each person is told about their own transfer');
});

test('the buyer’s figures do not move with the seller’s bank transfer charge', () => {
  const figures = () => JSON.stringify([
    collectTotal({ amount: 10_000, feeBearer: 'SENDER' }), collectTotal({ amount: 10_000, feeBearer: 'SPLIT' }), feeShares(10_000, 'SENDER'), feeShares(10_000, 'RECIPIENT'),
    refundBreakdown({ paid: 10_400, gatewayFee: 400, reason: 'MUTUAL' }), refundBreakdown({ paid: 10_400, gatewayFee: 400, reason: 'SELLER_CANCEL' }),
  ]);
  const withTiers = figures();
  process.env.PAYOUT_SEND_COST_NGN = '500';
  assert.equal(figures(), withTiers);
  assert.equal(collectTotal({ amount: 10_000, feeBearer: 'SENDER' }), 10_400);
  assert.equal(refundBreakdown({ paid: 10_400, gatewayFee: 400, reason: 'MUTUAL' }).refund, 10_000);
});

// ---------------------------------------------------------------- 8 · unused money going back to a buyer

test('unused delivery money goes back to the buyer less the bank transfer charge, and the buyer is told', async () => {
  const { flw } = seed(12_500, { deliveryFee: 2_500, deliveryFeeState: 'QUOTED', category: 'physical_goods' });
  await payouts({});
  await payouts({});
  assert.deepEqual(flw.refunds.map((r: any) => r.amount), [2_490], '₦2,500 less the ₦10 charge for a transfer of that size');
  assert.deepEqual(sent(flw), [9_975], 'the seller is paid the item, less the charge on their own transfer');
  const note = db.rows('Activity').find(r => r.userId === 'buyer' && r.heading === 'Partial refund started')!;
  assert.equal(note.supportingText, '₦2,490 is on its way back to you. ₦10 bank transfer charge taken.');
});

test('the refund charge can be set flat, or to nothing, by its env value', async () => {
  process.env.REFUND_SEND_COST_NGN = '0';
  const { flw } = seed(12_500, { deliveryFee: 2_500, deliveryFeeState: 'QUOTED', category: 'physical_goods' });
  await payouts({});
  assert.deepEqual(flw.refunds.map((r: any) => r.amount), [2_500]);
  assert.equal(db.rows('Activity').find(r => r.userId === 'buyer' && r.heading === 'Partial refund started')!.supportingText, '₦2,500 is on its way back to you.');
});

test('unused money smaller than the charge for sending it is not sent', async () => {
  const { flw } = seed(12_500, { deliveryFee: 2_500, deliveryFeeState: 'BOOKED', deliveryBookedPrice: 2_492, category: 'physical_goods' }); // ₦8 left over
  await payouts({});
  assert.equal(flw.refunds.length, 0);
  assert.deepEqual(sent(flw), [9_975]);
});

// ---------------------------------------------------------------- 3 · the payment fee on a refund (no debts)

test('the payment fee stays out of every refund except a seller’s own cancellation, where Cleer absorbs it; the seller never owes it', () => {
  const b = (reason: any) => { const r = refundBreakdown({ paid: 5_275, gatewayFee: 275, reason }); return [r.refund, r.feeKept, r.recoverFromSeller]; };
  // The seller's doing: the fee is still not returned, and nothing is taken from the seller's later payouts.
  assert.deepEqual(b('SELLER_DECLINED'), [5_000, 275, 0]);
  assert.deepEqual(b('STOCK_UNAVAILABLE'), [5_000, 275, 0]);
  // CEO, 20 Dec 2026: the seller chose to cancel, so the buyer gets everything back.
  assert.deepEqual(b('SELLER_CANCEL'), [5_275, 0, 0]);
  assert.deepEqual(b('SELLER_NO_DELIVERY'), [5_000, 275, 0]);
  assert.deepEqual(b('DISPUTE_BUYER'), [5_000, 275, 0]);
  assert.deepEqual(b('PROHIBITED'), [5_000, 275, 0]);
  // Nobody's fault, or the buyer's timing: the same figures.
  assert.deepEqual(b('NOT_ACCEPTED'), [5_000, 275, 0]);
  assert.deepEqual(b('BOOKING_EXPIRED'), [5_000, 275, 0]);
  assert.deepEqual(b('RETAINER_EXPIRED'), [5_000, 275, 0]);
  assert.deepEqual(b('BUYER_BEFORE_ACCEPT'), [5_000, 275, 0]);
  assert.deepEqual(b('MUTUAL'), [5_000, 275, 0]);
  // Staff can no longer hand the fee back or put it on the seller.
  const admin = refundBreakdown({ paid: 5_275, gatewayFee: 275, reason: 'ADMIN', adminFeeToBuyer: true, adminRecover: true });
  assert.deepEqual([admin.refund, admin.feeKept, admin.feeToBuyer, admin.recoverFromSeller], [5_000, 275, false, 0]);
  // No reason hands the fee back to the buyer, and none leaves it owed by the seller.
  for (const [reason, pol] of Object.entries(FEE_POLICY)) assert.deepEqual([pol.feeToBuyer, pol.recoverFromSeller], [reason === 'SELLER_CANCEL' || reason === 'TRIP_NOT_MADE', false], reason);
  // A deal paid under a retired fee-free promo had no fee collected, so there is none to keep or to recover.
  const waived = refundBreakdown({ paid: 5_000, gatewayFee: 100, reason: 'NOT_ACCEPTED', feeWaived: true });
  assert.deepEqual([waived.refund, waived.feeKept, waived.recoverFromSeller], [5_000, 0, 0]);
});

test('a seller who declines a deal the buyer had paid for owes nothing: the buyer’s refund is short by the payment fee', async () => {
  // With the reason written by the server, and for an older build that only wrote the status.
  for (const cancelReason of ['SELLER_DECLINED', undefined]) {
    const { a, flw } = seed(5_000, { status: 'AWAITING_RECIPIENT' });
    const declined = { ...a, status: 'REJECTED', ...(cancelReason ? { cancelReason } : {}), lastUpdatedBy: 'seller' };
    await refunds(stream(a, declined), {} as any, () => {});
    await refunds(stream(a, declined), {} as any, () => {});
    assert.deepEqual(flw.refunds.map((r: any) => r.amount), [5_000], 'paid 5,275 less the 275 fee');
    assert.equal(db.rows('FeeRecovery').length, 0);
    const [row] = db.rows('Refund');
    assert.deepEqual([row.amount, row.feeKept, row.feeRefunded, row.cancelReason], [5_000, 275, false, 'SELLER_DECLINED']);
    const toSeller = db.rows('Activity').filter(r => r.userId === 'seller');
    assert.equal(toSeller.filter(r => r.heading === 'You declined a paid deal').length, 0);
    assert.equal(toSeller.filter(r => /payout|payment fee|owe/i.test(`${r.heading} ${r.supportingText}`)).length, 0, 'the seller is not told of any debt');
    assert.match(db.rows('Activity').find(r => r.userId === 'buyer' && /^Refund/.test(r.heading))!.supportingText, /The ₦ 275\.00 payment fee isn’t refundable\.$/);
  }
});

test('the cancel preview shows the same figures the refund is worked out with', async () => {
  seed(5_000, { status: 'FUNDED' });
  const options: any = await cancelAction(db.client(), 'buyer', 'cancelOptions', { agreementId: ID });
  for (const reason of ['MUTUAL', 'SELLER_CANCEL', 'SELLER_NO_DELIVERY', 'BUYER_BEFORE_ACCEPT', 'SELLER_DECLINED'] as const) {
    assert.deepEqual(options.refundPreview[reason], refundBreakdown({ paid: 5_275, gatewayFee: 275, reason, feeWaived: undefined, deliverySpent: 0, buyerCharges: 0, creditedBack: 0 }), reason);
    assert.deepEqual([options.refundPreview[reason].refund, options.refundPreview[reason].feeKept, options.refundPreview[reason].recoverFromSeller], reason === 'SELLER_CANCEL' ? [5_275, 0, 0] : [5_000, 275, 0], reason);
  }
});

test('the cancel preview for a deal with a courier already booked matches the refund that is sent', async () => {
  const { a, flw } = seed(12_500, { status: 'IN_PROGRESS', deliveryFee: 2_500, deliveryFeeState: 'BOOKED', category: 'physical_goods' });
  const options: any = await cancelAction(db.client(), 'seller', 'cancelOptions', { agreementId: ID });
  assert.deepEqual([options.refundPreview.SELLER_CANCEL.refund, options.refundPreview.SELLER_CANCEL.feeKept, options.refundPreview.SELLER_CANCEL.deliveryKept, options.refundPreview.SELLER_CANCEL.recoverFromSeller],
    [10_462.5, 0, 2_500, 0], 'paid 12,962.50 less the 2,500 courier fee; the seller cancelled, so the 462.50 fee goes back');
  process.env.REFUND_SEND_COST_NGN = '0';
  const cancelled = { ...a, status: 'CANCELLED', cancelReason: 'SELLER_CANCEL' };
  await refunds(stream(a, cancelled), {} as any, () => {});
  assert.deepEqual(flw.refunds.map((r: any) => r.amount), [options.refundPreview.SELLER_CANCEL.refund]);
  assert.equal(db.rows('FeeRecovery').length, 0);
});

test('a shop that took a paid order for an item it no longer had owes nothing: the refund is short by the payment fee', async () => {
  const { a, flw } = seed(5_000, { status: 'AWAITING_FUNDING' });
  const cancelled = { ...a, status: 'CANCELLED', cancelReason: 'STOCK_UNAVAILABLE' };
  await refunds(stream(a, cancelled), {} as any, () => {});
  await refunds(stream(a, cancelled), {} as any, () => {});
  assert.deepEqual(flw.refunds.map((r: any) => r.amount), [5_000]);
  assert.equal(db.rows('FeeRecovery').length, 0);
  assert.equal(db.rows('Refund')[0].feeKept, 275);
});

test('an open row from an earlier deal is not taken from the seller’s next payout, and stays open', async () => {
  const { flw } = seed(10_000);
  db.seed('FeeRecovery', { id: 'FEE-other', sellerId: 'seller', sellerIds: ['seller'], agreementId: 'other', amount: 100, reason: 'SELLER_DECLINED', status: 'OPEN' });
  await payouts({});
  await payouts({});
  assert.deepEqual(sent(flw), [9_975], '₦10,000 less only the ₦25 bank transfer charge');
  assert.deepEqual(db.rows('FeeRecovery').map(r => [r.id, r.status, r.amount, r.recoveredOnPayoutId]), [['FEE-other', 'OPEN', 100, undefined]]);
  assert.deepEqual(db.rows('Activity').filter(r => r.userId === 'seller' && r.heading === 'Payout sent').map(n => n.supportingText), ['₦9,975 sent to your bank account for Logo design. ₦25 bank transfer charge taken.']);
});

for (const reason of ['NOT_ACCEPTED', 'BOOKING_EXPIRED', 'RETAINER_EXPIRED'] as const) {
  test(`${reason}: the refund is what was paid less the payment fee, and no seller is charged`, async () => {
    const { a, flw } = seed(5_000, { status: reason === 'NOT_ACCEPTED' ? 'AWAITING_RECIPIENT' : 'AWAITING_FUNDING' });
    const cancelled = { ...a, status: 'CANCELLED', cancelReason: reason };
    await refunds(stream(a, cancelled), {} as any, () => {});
    assert.deepEqual(flw.refunds.map((r: any) => r.amount), [5_000]);
    assert.equal(db.rows('FeeRecovery').length, 0);
    assert.equal(db.rows('Refund')[0].feeKept, 275);
    assert.match(db.rows('Activity').find(r => r.userId === 'buyer' && /^Refund/.test(r.heading))!.supportingText, /The ₦ 275\.00 payment fee isn’t refundable\.$/);
  });
}

// ---------------------------------------------------------------- 5 · a new payout bank waits: an hour for a first bank, a day for a changed one

/** A stand-in for the account security table. */
function securityTable() {
  const items = new Map<string, any>();
  return { items, send: async (command: any) => {
    const input = command.input;
    if (input.Item) {
      if (input.ConditionExpression && items.has(input.Item.id)) throw Object.assign(new Error('exists'), { name: 'ConditionalCheckFailedException' });
      items.set(input.Item.id, input.Item); return {};
    }
    return { Item: items.get(input.Key.id) };
  } };
}
/** Runs with the account security table in place, as it is when deployed. */
async function withSecurity<T>(run: (table: ReturnType<typeof securityTable>) => Promise<T>): Promise<T> {
  const table = securityTable();
  const before = { store: releaseStore.current, table: process.env.ACCOUNT_SECURITY_TABLE };
  releaseStore.current = table; process.env.ACCOUNT_SECURITY_TABLE = 'security';
  try { return await run(table); } finally {
    releaseStore.current = before.store;
    if (before.table === undefined) delete process.env.ACCOUNT_SECURITY_TABLE; else process.env.ACCOUNT_SECURITY_TABLE = before.table;
  }
}
const H = 3_600_000;

test('a new seller’s first bank, saved in the last hour, holds the payout for that hour, and the seller is told once', () => withSecurity(async () => {
  const { flw } = seed(10_000);
  const savedAt = Date.now() - 30 * 60_000;
  db.seed('PayoutDestination', { ...db.rows('PayoutDestination')[0], createdAt: new Date(savedAt).toISOString() });
  await payouts({});
  await payouts({});
  assert.equal(flw.transfers.length, 0);
  assert.equal(RULES.payouts.newBankHoldMs, H);
  assert.equal(Date.parse(db.table('User').get('seller')!.firstPayoutHoldUntil), savedAt + H, 'the hold is written to the account');
  const notes = db.rows('Activity').filter(r => r.userId === 'seller' && r.heading === 'Payout waiting: new bank account');
  assert.equal(notes.length, 1);
  assert.match(notes[0].supportingText, /^Your first payout to a new bank account waits a short time as a safety check\. It will be sent after /);
  // An hour and a minute after the bank was saved, the payout goes.
  db.seed('PayoutDestination', { ...db.rows('PayoutDestination')[0], createdAt: new Date(Date.now() - 61 * 60_000).toISOString() });
  db.seed('User', { ...db.table('User').get('seller')!, firstPayoutHoldUntil: new Date(Date.now() - 1000).toISOString() });
  await payouts({});
  assert.deepEqual(sent(flw), [9_975]);
}));

test('a bank more than an hour old pays at once, with or without a record that it is the first', async () => {
  await withSecurity(async () => {
    const { flw } = seed(10_000);
    db.seed('PayoutDestination', { ...db.rows('PayoutDestination')[0], createdAt: new Date(Date.now() - 61 * 60_000).toISOString() });
    await payouts({});
    assert.equal(flw.transfers.length, 1);
    assert.equal(db.table('User').get('seller')!.firstPayoutHoldUntil, undefined);
  });
  // No security table: nothing says this is the person's first bank. Owner, 18 Dec 2026: the wait is the same hour.
  const { flw } = seed(10_000);
  const savedAt = Date.now() - 61 * 60_000;
  db.seed('PayoutDestination', { ...db.rows('PayoutDestination')[0], createdAt: new Date(savedAt).toISOString() });
  await payouts({});
  assert.equal(flw.transfers.length, 1);
  assert.equal(db.table('User').get('seller')!.firstPayoutHoldUntil, undefined);
});

test('a bank added to an account that already has one waits the same hour, not a day', () => withSecurity(async () => {
  const { flw } = seed(10_000);
  const savedAt = Date.now() - 30 * 60_000;
  db.seed('PayoutDestination', { ...db.rows('PayoutDestination')[0], createdAt: new Date(savedAt).toISOString() });
  db.seed('PayoutDestination', { accountNumber: '2222222222', bankCode: '044', accountName: 'Seller Person', userId: 'seller', currency: 'NGN', createdAt: new Date(NEW_BANK_HOLD_FROM_MS - 1000).toISOString() });
  await payouts({});
  assert.equal(flw.transfers.length, 0);
  assert.equal(Date.parse(db.table('User').get('seller')!.firstPayoutHoldUntil), savedAt + H);
}));

test('removing the old account and adding another does not make a seller new again', () => withSecurity(async (table) => {
  // The account they had first is remembered when it is removed (clientWrite removePayoutAccount → claimFirstBank).
  assert.equal(await claimFirstBank('seller', { accountNumber: '2222222222', bankCode: '044' }), true);
  assert.equal(await claimFirstBank('seller', { accountNumber: '2222222222', bankCode: '044' }), true, 'the same account is still the first');
  const { flw } = seed(10_000);
  const savedAt = Date.now() - 30 * 60_000;
  db.seed('PayoutDestination', { ...db.rows('PayoutDestination')[0], createdAt: new Date(savedAt).toISOString() });
  await payouts({});
  // Owner, 18 Dec 2026: a replacement account waits the same hour as a first one.
  assert.equal(flw.transfers.length, 0);
  assert.equal(Date.parse(db.table('User').get('seller')!.firstPayoutHoldUntil), savedAt + H);
  assert.equal(table.items.get('FIRSTBANK#seller').accountNumber, '2222222222', 'the first account on record is unchanged');
  assert.equal(await claimFirstBank('seller', { accountNumber: '1', bankCode: '2' }, table, undefined), false, 'nowhere to keep it: not a first bank');
  // isFirstBank: the only saved account, and the one on record.
  const dest = db.rows('PayoutDestination')[0];
  assert.equal(await isFirstBank(db.client(), 'seller', dest), false);
  assert.equal(await isFirstBank(db.client(), 'seller', dest, async () => true), true);
  assert.equal(await isFirstBank(db.client(), 'other', dest, async () => true), false, 'only the owner');
}));

test('a bank added before this rule, or more than a day ago, is not held', async () => {
  for (const createdAt of [undefined, new Date(NEW_BANK_HOLD_FROM_MS - 1000).toISOString(), new Date(Date.now() - 25 * H).toISOString()]) {
    const { flw } = seed(10_000);
    db.seed('PayoutDestination', { ...db.rows('PayoutDestination')[0], createdAt });
    await payouts({});
    assert.equal(flw.transfers.length, 1, String(createdAt));
    assert.equal(db.table('User').get('seller')!.firstPayoutHoldUntil, undefined);
  }
  const now = new Date().toISOString();
  assert.equal(newBankHoldEndsMs({ userId: 'seller', createdAt: now }, 'seller'), Date.parse(now) + RULES.payouts.newBankHoldMs);
  assert.equal(newBankHoldEndsMs({ userId: 'seller', createdAt: now }, 'seller', 0, Date.now(), false), Date.parse(now) + RULES.payouts.newBankHoldMs, 'not a first bank: the same hour');
  assert.equal(newBankHoldEndsMs({ userId: 'someone-else', createdAt: now }, 'seller'), 0, 'only the owner of the account is held by it');
  assert.equal(newBankHoldEndsMs(null, 'seller'), 0);
});

test('after a password reset or number recovery in the last day, even a first bank waits a day, not an hour', async () => {
  const now = Date.now();
  const bank = { userId: 'seller', createdAt: new Date(now - 5 * H).toISOString() };
  assert.equal(newBankHoldEndsMs(bank, 'seller', 0, now), now - 4 * H, 'no reset: the hour is long over');
  assert.equal(newBankHoldEndsMs(bank, 'seller', now - 2 * H, now), now + 19 * H, 'reset two hours ago: a day from when the bank was saved');
  assert.equal(newBankHoldEndsMs(bank, 'seller', now - 23 * H, now), now + 19 * H);
  assert.equal(newBankHoldEndsMs(bank, 'seller', now - 25 * H, now), now - 4 * H, 'a reset more than a day ago no longer counts');
  assert.equal(newBankHoldEndsMs(bank, 'seller', now + 60_000, now), now + 19 * H, 'a reset time ahead of the clock counts');
  // The lookups: made only while the account is inside the longest wait; what cannot be read means the longer wait.
  let reads = 0, firstReads = 0;
  const read = (at: number) => async () => { reads++; return at; };
  const first = async () => { firstReads++; return true; };
  const never = async () => false;
  assert.equal(await newBankHoldAfterResetCheck(bank, 'seller', read(now - 2 * H), undefined, now, never, first), now + 19 * H);
  assert.equal(firstReads, 0, 'after a reset it does not matter whose first bank it is');
  assert.equal(await newBankHoldAfterResetCheck(bank, 'seller', read(0), undefined, now, never, first), now - 4 * H);
  assert.equal(await newBankHoldAfterResetCheck(bank, 'seller', read(0), undefined, now, never), now - 4 * H, 'not known to be a first bank: still the hour');
  assert.equal(reads, 3);
  const old = { userId: 'seller', createdAt: new Date(now - 25 * H).toISOString() };
  assert.equal(await newBankHoldAfterResetCheck(old, 'seller', read(now - H), undefined, now, never, first), now - 24 * H, 'a bank older than a day is never held');
  assert.equal(reads, 3, 'and nothing is read for it');
  let failed = 0;
  assert.equal(await newBankHoldAfterResetCheck(bank, 'seller', async () => { throw new Error('table down'); }, () => { failed++; }, now, never, first), now + 19 * H);
  assert.equal(await newBankHoldAfterResetCheck(bank, 'seller', read(0), () => { failed++; }, now, never, async () => { throw new Error('table down'); }), now - 4 * H);
  assert.equal(failed, 2);
});

test('a bank account whose wait staff ended early is not held, and an account lock is never offered for release', async () => {
  const now = Date.now();
  const fresh = { userId: 'seller', accountNumber: '0123456789', bankCode: '058', createdAt: new Date(now - 60_000).toISOString() };
  const table = securityTable();
  assert.equal(await holdReleased('seller', fresh, table, 'security'), false);
  assert.equal(await recordHoldRelease('seller', fresh, 'staff', now, table, 'security'), true);
  assert.equal(await holdReleased('seller', fresh, table, 'security'), true);
  assert.equal(await holdReleased('seller', { ...fresh, accountNumber: '9999999999' }, table, 'security'), false, 'only that one account');
  assert.equal(await holdReleased('other', fresh, table, 'security'), false);
  assert.ok([...table.items.values()][0].expiresAt * 1000 > Date.parse(fresh.createdAt) + 24 * H, 'kept until no wait could still apply');
  assert.equal(await recordHoldRelease('seller', fresh, 'staff', now, table, undefined), false, 'nowhere to save it: not released');
  const reset = async () => now - H;
  assert.equal(await newBankHoldAfterResetCheck(fresh, 'seller', reset, undefined, now, async () => true), 0);
  assert.equal(await newBankHoldAfterResetCheck(fresh, 'seller', reset, undefined, now, async () => false), Date.parse(fresh.createdAt) + 24 * H);
  assert.equal(await newBankHoldAfterResetCheck(fresh, 'seller', reset, undefined, now, async () => { throw new Error('table down'); }), Date.parse(fresh.createdAt) + 24 * H, 'a release that cannot be read is no release');
  assert.equal(newBankWaitFor({ id: 'seller' }, fresh, now, true), null);
  assert.deepEqual(newBankWaitFor({ id: 'seller' }, fresh, now), { until: new Date(Date.parse(fresh.createdAt) + H).toISOString() });
  assert.deepEqual(newBankWaitFor({ id: 'seller' }, fresh, now, false, false), { until: new Date(Date.parse(fresh.createdAt) + H).toISOString() }, 'a changed bank: the same hour');
  const day = new Date(Date.parse(fresh.createdAt) + 24 * H).toISOString();
  assert.deepEqual(newBankWaitFor({ id: 'seller', firstPayoutHoldUntil: day }, fresh, now), { until: day }, 'the saved day-long wait');
  assert.deepEqual(newBankWaitFor({ id: 'seller', firstPayoutHoldUntil: new Date(now + 30 * 24 * H).toISOString() }, fresh, now), { locked: true });
  assert.equal(newBankWaitFor({ id: 'seller' }, { ...fresh, createdAt: new Date(now - 2 * H).toISOString() }, now), null);
  assert.equal(newBankWaitFor({ id: 'seller' }, { ...fresh, userId: 'other' }, now), null);
  // In the payout run: a released account pays at once.
  await withSecurity(async () => {
    const { flw } = seed(10_000);
    const dest = { ...db.rows('PayoutDestination')[0], createdAt: new Date().toISOString() };
    db.seed('PayoutDestination', dest);
    await recordHoldRelease('seller', dest, 'staff');
    await payouts({});
    assert.equal(flw.transfers.length, 1);
  });
});

test('a new bank never shortens a hold that already ends later', async () => {
  const { flw } = seed(10_000);
  const later = new Date(Date.now() + 40 * H).toISOString();
  db.seed('User', { ...db.table('User').get('seller')!, firstPayoutHoldUntil: later });
  db.seed('PayoutDestination', { ...db.rows('PayoutDestination')[0], createdAt: new Date().toISOString() });
  await payouts({});
  assert.equal(flw.transfers.length, 0);
  assert.equal(db.table('User').get('seller')!.firstPayoutHoldUntil, later);
  assert.equal(await holdForNewBank(db.client(), 'seller'), Date.parse(later));
  assert.equal(db.table('User').get('seller')!.firstPayoutHoldUntil, later);
  // With no hold, or an earlier one, it is set to an hour from now.
  db.seed('User', { ...db.table('User').get('seller')!, firstPayoutHoldUntil: new Date(Date.now() + 60_000).toISOString() });
  const until = await holdForNewBank(db.client(), 'seller');
  assert.ok(Math.abs(until - (Date.now() + RULES.payouts.newBankHoldMs)) < 5_000);
  assert.equal(Date.parse(db.table('User').get('seller')!.firstPayoutHoldUntil), until);
});

test('a collaborator’s new bank holds the split payout too', async () => {
  const { flw } = seed(100_000, { collaboratorPayoutPlan: JSON.stringify([{ id: 'partner', name: 'Amaka P.', percent: 4 }]) });
  db.seed('User', { id: 'partner', phoneNumber: '+2348011111111', isPhoneVerified: true, kycTier: 'NIN', firstName: 'Amaka', lastName: 'Person', legalFirstName: 'Amaka', legalLastName: 'Person', accountStatus: 'ACTIVE' });
  db.seed('PayoutDestination', { accountNumber: '1111111111', bankCode: '058', accountName: 'Amaka Person', userId: 'partner', currency: 'NGN', createdAt: new Date().toISOString() });
  await payouts({});
  assert.equal(flw.transfers.length, 0);
  assert.ok(Date.parse(db.table('User').get('partner')!.firstPayoutHoldUntil) > Date.now());
});

test('a released refund retries once, for exactly the amount Flutterwave confirms failed', async () => {
  const { flw } = seed(10_000, { status: 'RELEASED' });
  const id = `REF-${ID}-SPLIT`;
  db.seed('Refund', { id, agreementId: ID, transactionId: 't1', chargeId: 'chg_1',
    flutterwaveRefundId: 'rfd_old', currency: 'NGN', amount: 1000, status: 'FAILED',
    participants: ['buyer', 'seller'], lastUpdatedBy: 'REFUND_RETRY_APPROVED:staff' });
  flw.refundRecords.rfd_old = { id: 'rfd_old', charge_id: 'chg_1', amount_refunded: 1000, status: 'pending' };
  await payouts({});
  assert.equal(flw.refunds.length, 0);
  flw.refundRecords.rfd_old.status = 'failed';
  await payouts({});
  await payouts({});
  assert.deepEqual(flw.refunds.map(row => row.amount), [1000]);
  assert.equal(db.table('Refund').get(`${id}-RETRY`)?.status, 'SUCCESSFUL');
  assert.equal(db.table('Agreement').get(ID)?.status, 'RELEASED');
  assert.equal(flw.transfers.length, 0);
});

test('a staged cancellation keeps the payment fee after an earlier stage payout', async () => {
  const { a, flw } = seed(10_000, { status: 'IN_PROGRESS', disbursementType: 'MILESTONES', feeBearer: 'SENDER' });
  db.seed('Payout', { id: 'stage-pay', agreementId: ID, milestoneId: 'first', amount: 4990, fee: 10, currency: 'NGN', status: 'SUCCESSFUL' });
  await (refunds as any)(stream(a, { ...a, status: 'CANCELLED', cancelReason: 'ADMIN' }));
  assert.equal(flw.refunds.length, 1);
  assert.ok(flw.refunds[0].amount <= 5000);
});

test('a split with seller-borne payment fees deducts the whole fee, not just the seller’s split', async () => {
  const { flw } = seed(10_000, { feeBearer: 'RECIPIENT', statusReason: 'SPLIT:50' });
  flw.charges.chg_1.amount = 10_000;
  await payouts({});
  assert.deepEqual(sent(flw), [5000 - gatewayFeeFor(10_000) - payoutSendCost(5000 - gatewayFeeFor(10_000))]);
  assert.equal(flw.refunds[0].amount, 5000 - refundSendCost(5000));
});

test('legacy refund lookup matches the original charge before a retry is allowed', async () => {
  const { verifiedRefundStatus } = await import('../functions/shared/outflow-refresh');
  const previous = process.env.FLW_V3_SECRET_KEY;
  const originalFetch = globalThis.fetch;
  process.env.FLW_V3_SECRET_KEY = 'fake-test-key';
  const row = { chargeId: 'v3_123', flutterwaveRefundId: '456', amount: 1000 };
  try {
    globalThis.fetch = (async (url: string) => {
      assert.match(String(url), /\/v3\/refunds\/456$/);
      return Response.json({ id: 456, transaction_id: 123, amount_refunded: 0, status: 'failed' });
    }) as typeof fetch;
    assert.equal(await verifiedRefundStatus(row, '', 'sandbox'), 'failed');
    await assert.rejects(verifiedRefundStatus({ ...row, chargeId: 'v3_999' }, '', 'sandbox'), /does not match/);
  } finally {
    globalThis.fetch = originalFetch;
    if (previous === undefined) delete process.env.FLW_V3_SECRET_KEY;
    else process.env.FLW_V3_SECRET_KEY = previous;
  }
});
