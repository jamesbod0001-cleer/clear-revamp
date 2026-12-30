import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';

// Edge-Limit-Mid "accept anyway": the seller accepts a deal that is over their daily limit; the buyer pays as usual;
// the whole payout waits until the part over has been counted within a day's limit (shared/over-limit-hold.ts).
process.env.PAYOUT_SEND_COST_NGN = '0';
process.env.REFUND_SEND_COST_NGN = '0';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { acceptBuyerInvitation } = await import('../functions/shared/cancel');
const { updateVolume } = await import('../functions/shared/volume-reservations');
const { dayRowId, lagosDay, overLimitRowId, OVER_LIMIT_HOLD, assertWithinLimit } = await import('../functions/shared/limits');
const { overLimitOffer, checkSellerLimit, settleOverLimit, overLimitPayoutWaits, liftOverLimitHold, overLimitCaseId } = await import('../functions/shared/over-limit-hold');
const { handler: payouts } = await import('../functions/process-payouts/handler');

const code = 'ABCD-EFGH-JKLM';
const request = { shortCode: code, payoutAccountNumber: '0123456789', payoutBankCode: '058' };
const TODAY = lagosDay();
const usedToday = (id: string, amount: number) => db.seed('VolumeLedger', { id: dayRowId(id, TODAY), userId: id, agreementId: `DAY#${TODAY}`, amount, status: 'COUNTED' });
const today = (id: string) => db.table('VolumeLedger').get(dayRowId(id))?.amount ?? 0;
const carry = () => db.table('VolumeLedger').get(overLimitRowId('a', 'seller'));
/** The Lagos day moves on: yesterday's use no longer counts. */
const newDay = () => db.table('VolumeLedger').delete(dayRowId('seller'));

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Okafor', kycTier: 'PHONE', lifetimeVolume: 40000, accountStatus: 'ACTIVE' });
  db.seed('User', { id: 'buyer', firstName: 'Buyer', lastName: 'Bello', kycTier: 'PHONE', lifetimeVolume: 0 });
  // ₦40,000 of the seller's ₦50,000 already used today: ₦9,999 of a ₦30,000 deal fits (PHONE stays below the limit).
  usedToday('seller', 40000);
  db.seed('Agreement', { id: 'a', shortCode: code, initiatorId: 'buyer', senderId: 'buyer', initiatorRole: 'SENDER', status: 'AWAITING_RECIPIENT',
    amount: 30000, currency: 'NGN', participants: ['buyer'], disbursementType: 'ONE_TIME' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', currency: 'NGN', accountName: 'Seller Okafor', userId: 'seller' });
});

test('the part over is worked out from the seller’s own limit, and only offered where it can be counted later', () => {
  assert.deepEqual(overLimitOffer({ tier: 'PHONE', limit: 50000, remaining: 10000 }, 30000, {}), { amount: 30000, fits: 9999, overBy: 20001, allowed: true });
  assert.equal(overLimitOffer({ tier: 'PHONE', limit: 50000, remaining: 10000 }, 5000, {}).allowed, false, 'nothing over');
  assert.equal(overLimitOffer({ tier: 'PHONE', limit: 50000, remaining: 10000 }, 30000, { disbursementType: 'MILESTONES' }).allowed, false, 'not for staged deals');
  assert.equal(overLimitOffer({ tier: 'PHONE', limit: 0, remaining: 0 }, 30000, {}).allowed, false, 'not where ID is required first');
  assert.equal(overLimitOffer({ tier: 'PHONE', limit: 50000, remaining: 0 }, 100001, {}).allowed, false, 'not more than a day’s limit over');
});

test('accepting anyway is refused without asking, and where ID is required before any deal', async () => {
  await assert.rejects(acceptBuyerInvitation(db.client(), 'seller', request), /LIMIT_EXCEEDED/);
  assert.equal(carry(), undefined);
  process.env.ID_REQUIRED_FROM_DAY_ONE = 'true';
  try { await assert.rejects(checkSellerLimit(db.client(), 'seller', db.table('Agreement').get('a') as any, true), /LIMIT_EXCEEDED/); }
  finally { delete process.env.ID_REQUIRED_FROM_DAY_ONE; }
});

test('accept anyway records the part over once, server-side, and audit-logs it', async () => {
  const r: any = await acceptBuyerInvitation(db.client(), 'seller', { ...request, acceptOverLimit: true });
  assert.equal(r.accepted, true);
  assert.equal(db.table('Agreement').get('a')!.status, 'AWAITING_FUNDING');
  assert.deepEqual([carry()!.amount, carry()!.status, carry()!.userId, carry()!.agreementId], [20001, 'RESERVED', 'seller', 'a']);
  await acceptBuyerInvitation(db.client(), 'seller', { ...request, acceptOverLimit: true }); // a retry (resume)
  assert.equal(db.rows('VolumeLedger').filter(x => String(x.id).startsWith('OVERLIMIT#')).length, 1);
  const logs = db.rows('AdminAuditLog').filter(l => l.action === 'limit.acceptOverLimit');
  assert.equal(logs.length, 1);
  assert.deepEqual(JSON.parse(logs[0].after), { itemAmount: 30000, withinLimit: 9999, overBy: 20001, tier: 'PHONE', limit: 50000, remaining: 10000 });
});

test('an acceptance that stopped before the part over was recorded records it when the seller tries again', async () => {
  let failLedger = true;
  const base: any = db.client();
  const flaky = { ...base, models: new Proxy(base.models, { get: (t, k) => k === 'VolumeLedger'
    ? { ...t.VolumeLedger, create: async (input: any) => failLedger ? { data: null, errors: [{ errorType: 'Unavailable' }] } : t.VolumeLedger.create(input) }
    : t[k as string] }) };
  await assert.rejects(acceptBuyerInvitation(flaky, 'seller', { ...request, acceptOverLimit: true }), /TRY_AGAIN/);
  assert.equal(db.table('Agreement').get('a')!.recipientId, 'seller', 'the acceptance itself was saved');
  assert.equal(carry(), undefined);
  failLedger = false;
  assert.equal((await acceptBuyerInvitation(flaky, 'seller', { ...request, acceptOverLimit: true }) as any).accepted, true);
  assert.deepEqual([carry()?.amount, carry()?.status], [20001, 'RESERVED']);
  assert.equal(db.table('Agreement').get('a')!.status, 'AWAITING_FUNDING');
});

test('the buyer pays normally; the seller holds only what fits, and everything else is still limited', async () => {
  await acceptBuyerInvitation(db.client(), 'seller', { ...request, acceptOverLimit: true });
  const a = db.table('Agreement').get('a')!;
  await updateVolume(a, 'reserve', db.client().volumeStore);
  assert.equal(today('seller'), 49999);
  assert.equal(today('buyer'), 30000);
  await updateVolume(a, 'reserve', db.client().volumeStore); // a retry holds nothing twice
  assert.equal(today('seller'), 49999);
  // Any other deal is checked against the limit as before.
  await assert.rejects(assertWithinLimit(db.client(), 'seller', 1), /LIMIT_EXCEEDED/);
  await assert.rejects(updateVolume({ id: 'b', senderId: 'other-buyer', recipientId: 'seller', amount: 1 }, 'reserve', db.client().volumeStore), /USER_NOT_FOUND|LIMIT_EXCEEDED/);
  db.seed('User', { id: 'other-buyer', kycTier: 'PHONE', lifetimeVolume: 0 });
  await assert.rejects(updateVolume({ id: 'b', senderId: 'other-buyer', recipientId: 'seller', amount: 1 }, 'reserve', db.client().volumeStore), /LIMIT_EXCEEDED/);
  // A carry row the server did not write for this seller (or a staged deal) carries nothing.
  db.seed('VolumeLedger', { id: overLimitRowId('c', 'seller'), userId: 'seller', agreementId: 'c', amount: 20001, status: 'RESERVED' });
  await assert.rejects(updateVolume({ id: 'c', senderId: 'buyer', recipientId: 'seller', amount: 30000, disbursementType: 'MILESTONES' }, 'reserve', db.client().volumeStore), /LIMIT_EXCEEDED/);
});

test('the payout waits, then is counted within the next day’s limit exactly once and released', async () => {
  await acceptBuyerInvitation(db.client(), 'seller', { ...request, acceptOverLimit: true });
  await updateVolume(db.table('Agreement').get('a')!, 'reserve', db.client().volumeStore);
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'PROCESSING_RELEASE' });
  const a = db.table('Agreement').get('a')!;
  assert.equal(await overLimitPayoutWaits(db.client(), a), true);
  let held = db.table('Agreement').get('a')!;
  assert.deepEqual([held.payoutHold, held.payoutHoldReason], [true, OVER_LIMIT_HOLD]);
  assert.equal(db.table('ExceptionCase').get(overLimitCaseId('a'))!.kind, 'LIMIT_BREACH');
  assert.match(db.table('Activity').get('over-limit-held-a')!.supportingText, /₦20,001 of this ₦30,000 deal was over your account limit/);
  assert.equal(await liftOverLimitHold(db.client(), held), false, 'still the same day: nothing fits');
  assert.equal(today('seller'), 49999);

  newDay();
  assert.equal(await liftOverLimitHold(db.client(), held), true);
  held = db.table('Agreement').get('a')!;
  assert.equal(held.payoutHold, false);
  assert.equal(carry()!.status, 'COUNTED');
  assert.equal(today('seller'), 20001, 'the part over is counted on the day it is let go');
  assert.equal(db.table('User').get('seller')!.lifetimeVolume, 40000 + 20001);
  assert.equal(db.table('ExceptionCase').get(overLimitCaseId('a'))!.status, 'RESOLVED');
  // No double release or double count.
  assert.equal(await settleOverLimit(db.client(), held as any), 'CLEAR');
  assert.equal(await liftOverLimitHold(db.client(), { ...held, payoutHold: true, payoutHoldReason: OVER_LIMIT_HOLD }), false);
  assert.equal(today('seller'), 20001);
  assert.equal(db.rows('AdminAuditLog').filter(l => l.action === 'limit.overLimitCounted').length, 1);
});

test('a part over bigger than one day’s room is counted over more than one day', async () => {
  db.seed('VolumeLedger', { id: overLimitRowId('a', 'seller'), userId: 'seller', agreementId: 'a', amount: 50000, status: 'RESERVED' });
  newDay();
  assert.equal(await settleOverLimit(db.client(), { id: 'a', recipientId: 'seller' }), 'WAITING');
  assert.deepEqual([carry()!.amount, today('seller')], [1, 49999]);
  newDay();
  assert.equal(await settleOverLimit(db.client(), { id: 'a', recipientId: 'seller' }), 'CLEAR');
  assert.equal(today('seller'), 1);
});

test('staff resolving the case let it go without waiting for the limit', async () => {
  db.seed('VolumeLedger', { id: overLimitRowId('a', 'seller'), userId: 'seller', agreementId: 'a', amount: 20001, status: 'RESERVED' });
  usedToday('seller', 50000);
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, recipientId: 'seller', status: 'PROCESSING_RELEASE', payoutHold: true, payoutHoldReason: OVER_LIMIT_HOLD });
  assert.equal(await liftOverLimitHold(db.client(), db.table('Agreement').get('a')), false);
  db.seed('ExceptionCase', { id: overLimitCaseId('a'), kind: 'LIMIT_BREACH', status: 'RESOLVED', agreementId: 'a' });
  assert.equal(await liftOverLimitHold(db.client(), db.table('Agreement').get('a')), true);
  assert.equal(today('seller'), 50000, 'a staff release is not counted against a day');
  assert.equal(carry()!.status, 'COUNTED');
});

test('the payout sweep keeps the whole payout until the part over is counted, then pays it once', async () => {
  db.tables.clear();
  const REF = 'ref-1';
  db.seed('Agreement', { id: 'a', amount: 1000, currency: 'NGN', status: 'PROCESSING_RELEASE', releaseEligibleAt: new Date(Date.now() - 60_000).toISOString(),
    senderId: 'buyer', recipientId: 'seller', initiatorRole: 'SENDER', initiatorId: 'buyer', participants: ['buyer', 'seller'],
    recipientAccountNumber: '0123456789', recipientBankCode: '058', disbursementType: 'ONE_TIME' });
  db.seed('Transaction', { id: 't1', agreementId: 'a', reference: REF, flutterwaveId: 'chg_1', status: 'SUCCESSFUL', amount: 1250, owner: 'buyer' });
  db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Person', accountStatus: 'ACTIVE', kycTier: 'PHONE', lifetimeVolume: 0 });
  db.seed('User', { id: 'buyer', firstName: 'Buyer', lastName: 'Person', phoneNumber: '+234' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', accountName: 'Seller Person', userId: 'seller', currency: 'NGN' });
  db.seed('VolumeLedger', { id: overLimitRowId('a', 'seller'), userId: 'seller', agreementId: 'a', amount: 400, status: 'RESERVED' });
  usedToday('seller', 50000);
  const flw = installFlutterwave({ charges: { chg_1: { id: 'chg_1', status: 'succeeded', amount: 1250, currency: 'NGN', reference: REF, meta: { cleer_agreement_id: 'a' } } } });
  await payouts({});
  await payouts({});
  assert.equal(flw.transfers.length, 0);
  assert.equal(db.table('Agreement').get('a')!.payoutHoldReason, OVER_LIMIT_HOLD);
  newDay();
  await payouts({}); // lifts the hold
  await payouts({}); // pays
  await payouts({});
  assert.equal(flw.transfers.length, 1);
  assert.equal(flw.transfers[0].payment_instruction.amount.value, 1000, 'the whole payout, once');
  assert.equal(today('seller'), 400);
});
