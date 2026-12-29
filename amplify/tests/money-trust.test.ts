import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';

// Money and trust fixes from the seller, buyer and rider walk-throughs (₦2,500 wig deal):
// one payout-name rule used early, the seller re-points a held payout themselves, and limits count the item only.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler: clientWrite } = await import('../functions/client-write/handler');
const { cancelAction } = await import('../functions/shared/cancel');
const { updateVolume } = await import('../functions/shared/volume-reservations');
const { lagosDay, dayRowId } = await import('../functions/shared/limits');

const { hashPin } = await import('../functions/shared/pin');

// Moving a deal's payout to another account needs the seller's PIN, as a release does.
const SELLER_PIN = '135790';
const NEEDS_PIN = ['useAnotherPayoutAccount', 'removePayoutAccount'];
const write = async (action: string, input: any, sub = 'seller') =>
  JSON.parse(await clientWrite({ identity: { sub }, arguments: { action, input: JSON.stringify(NEEDS_PIN.includes(action) ? { pin: SELLER_PIN, ...input } : input) } } as any) as string);

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', firstName: 'Tolu', lastName: 'Ade', kycTier: 'PHONE', accountStatus: 'ACTIVE', lifetimeVolume: 0, reservedVolume: 0 });
  db.seed('User', { id: 'seller', firstName: 'Ada', lastName: 'Okafor', kycTier: 'NIN', accountStatus: 'ACTIVE', lifetimeVolume: 0, reservedVolume: 0 });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '044', userId: 'seller', accountName: 'Ada Okafor' });
  db.seed('PayoutDestination', { accountNumber: '0987654321', bankCode: '058', userId: 'seller', accountName: 'Grace Bello' });
  db.seed('UserPin', { id: 'seller', hash: hashPin(SELLER_PIN), attempts: 0 });
});

const deal = (extra: any = {}) => db.seed('Agreement', {
  id: 'a', initiatorId: 'buyer', initiatorRole: 'SENDER', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'],
  status: 'AWAITING_RECIPIENT', amount: 2500, currency: 'NGN', disbursementType: 'ONE_TIME', category: 'physical_goods', description: 'Wig',
  recipientAccountNumber: 'PENDING', recipientBankCode: 'PENDING', ...extra,
});

test('a seller accepting with an account in someone else’s name is stopped before the deal, not after delivery', async () => {
  deal();
  await assert.rejects(cancelAction(db.client(), 'seller', 'acceptAsSeller', { agreementId: 'a', payoutAccountNumber: '0987654321', payoutBankCode: '058' }), /PAYOUT_NAME_MISMATCH.*Ada Okafor/);
  const ok: any = await cancelAction(db.client(), 'seller', 'acceptAsSeller', { agreementId: 'a', payoutAccountNumber: '0123456789', payoutBankCode: '044' });
  assert.equal(ok.accepted, true);
});

test('a payout held for a name mismatch is moved by the seller to an account in their name, which lifts the hold', async () => {
  deal({ status: 'PROCESSING_RELEASE', recipientAccountNumber: '0987654321', recipientBankCode: '058', payoutHold: true, payoutHoldReason: 'NAME_MISMATCH' });
  await assert.rejects(write('useAnotherPayoutAccount', { agreementId: 'a', accountNumber: '0987654321', bankCode: '058' }), /PAYOUT_NAME_MISMATCH/);
  await assert.rejects(write('useAnotherPayoutAccount', { agreementId: 'a', accountNumber: '0123456789', bankCode: '044' }, 'buyer'), /NOT_FOUND/);
  const out = await write('useAnotherPayoutAccount', { agreementId: 'a', accountNumber: '0123456789', bankCode: '044' });
  assert.equal(out.holdLifted, true);
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.recipientAccountNumber, '0123456789');
  assert.equal(a.payoutHold, false);
  // Once a payout is on its way, the account can't change.
  db.seed('Payout', { id: 'p1', agreementId: 'a', status: 'PENDING', amount: 2500 });
  await assert.rejects(write('useAnotherPayoutAccount', { agreementId: 'a', accountNumber: '0123456789', bankCode: '044' }), /TOO_LATE/);
});

test('when the bank kept refusing a payout and the tries are used up, moving it to another own account lifts the hold', async () => {
  deal({ status: 'PROCESSING_RELEASE', recipientAccountNumber: '0987654321', recipientBankCode: '058', payoutHold: true, payoutHoldReason: 'PAYOUT_FAILED' });
  for (const i of [1, 2, 3]) db.seed('Payout', { id: `f${i}`, agreementId: 'a', status: 'FAILED', amount: 2450, failureReason: 'Account restricted', createdAt: new Date(Date.now() - i * 3600_000).toISOString() });
  const out = await write('useAnotherPayoutAccount', { agreementId: 'a', accountNumber: '0123456789', bankCode: '044' });
  assert.equal(out.holdLifted, true);
  assert.equal(db.table('Agreement').get('a')!.payoutAttemptsBase, 3);
});

test('a payout held for another reason stays held when the account changes', async () => {
  deal({ status: 'PROCESSING_RELEASE', recipientAccountNumber: '0987654321', recipientBankCode: '058', payoutHold: true, payoutHoldReason: 'PAYOUT_FAILED' });
  const out = await write('useAnotherPayoutAccount', { agreementId: 'a', accountNumber: '0123456789', bankCode: '044' });
  assert.equal(out.holdLifted, false);
  assert.equal(db.table('Agreement').get('a')!.payoutHold, true);
});

test('a payout account still used by an open deal can’t be removed; once the deal moves it can', async () => {
  deal({ status: 'FUNDED', recipientAccountNumber: '0123456789', recipientBankCode: '044' });
  db.seed('Agreement', { id: 'done', recipientId: 'seller', status: 'RELEASED', amount: 9000, recipientAccountNumber: '0123456789', recipientBankCode: '044' });
  const refused = await write('removePayoutAccount', { accountNumber: '0123456789', bankCode: '044' });
  assert.equal(refused.removed, false);
  assert.equal(refused.reason, 'ACCOUNT_IN_USE');
  assert.equal(refused.openDeals, 1, 'released deals don’t count');
  assert.equal(refused.amount, 2500);
  assert.ok(db.table('PayoutDestination').get('0123456789044'), 'the account is kept');
  // Someone else can't remove it at all.
  await assert.rejects(write('removePayoutAccount', { accountNumber: '0123456789', bankCode: '044' }, 'buyer'), /NOT_FOUND/);
  // The seller moves the deal to their other account, then removal goes through.
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, recipientAccountNumber: '0987654321', recipientBankCode: '058' });
  const ok = await write('removePayoutAccount', { accountNumber: '0123456789', bankCode: '044' });
  assert.equal(ok.removed, true);
  assert.equal(db.table('PayoutDestination').get('0123456789044'), undefined);
});

test('the seller can move every open deal to another account and remove the old one in one step', async () => {
  db.seed('PayoutDestination', { accountNumber: '2222222222', bankCode: '057', userId: 'seller', accountName: 'Ada Okafor' });
  deal({ status: 'FUNDED', recipientAccountNumber: '0123456789', recipientBankCode: '044' });
  db.seed('Agreement', { id: 'b', recipientId: 'seller', status: 'AWAITING_FUNDING', amount: 4000, currency: 'NGN', recipientAccountNumber: '0123456789', recipientBankCode: '044' });
  // Not to an account in someone else's name.
  await assert.rejects(write('removePayoutAccount', { accountNumber: '0123456789', bankCode: '044', moveToAccountNumber: '0987654321', moveToBankCode: '058' }), /PAYOUT_NAME_MISMATCH/);
  assert.equal(db.table('Agreement').get('a')!.recipientAccountNumber, '0123456789');
  const ok = await write('removePayoutAccount', { accountNumber: '0123456789', bankCode: '044', moveToAccountNumber: '2222222222', moveToBankCode: '057' });
  assert.equal(ok.removed, true);
  assert.equal(db.table('Agreement').get('a')!.recipientAccountNumber, '2222222222');
  assert.equal(db.table('Agreement').get('b')!.recipientAccountNumber, '2222222222');
  assert.equal(db.table('PayoutDestination').get('0123456789044'), undefined);
});

test('a deal whose payout is on its way keeps the account from being removed, even when moving the rest', async () => {
  db.seed('PayoutDestination', { accountNumber: '2222222222', bankCode: '057', userId: 'seller', accountName: 'Ada Okafor' });
  deal({ status: 'PROCESSING_RELEASE', recipientAccountNumber: '0123456789', recipientBankCode: '044' });
  db.seed('Payout', { id: 'p1', agreementId: 'a', status: 'PENDING', amount: 2500 });
  const out = await write('removePayoutAccount', { accountNumber: '0123456789', bankCode: '044', moveToAccountNumber: '2222222222', moveToBankCode: '057' });
  assert.equal(out.removed, false);
  assert.equal(out.openDeals, 1);
  assert.ok(db.table('PayoutDestination').get('0123456789044'));
});

test('a later milestone can be moved to another account after an earlier one was paid', async () => {
  deal({ status: 'IN_PROGRESS', disbursementType: 'MILESTONES', recipientAccountNumber: '0123456789', recipientBankCode: '044' });
  db.seed('PayoutDestination', { accountNumber: '2222222222', bankCode: '057', userId: 'seller', accountName: 'Ada Okafor' });
  db.seed('Payout', { id: 'p1', agreementId: 'a', milestoneId: 'm1', status: 'SUCCESSFUL', amount: 1000 });
  assert.equal((await write('useAnotherPayoutAccount', { agreementId: 'a', accountNumber: '2222222222', bankCode: '057' })).ok, true);
  assert.equal(db.table('Agreement').get('a')!.recipientAccountNumber, '2222222222');
});

test('a deal already paid out doesn’t stop the account being removed', async () => {
  deal({ status: 'PROCESSING_RELEASE', recipientAccountNumber: '0123456789', recipientBankCode: '044' });
  db.seed('Payout', { id: 'p1', agreementId: 'a', status: 'SUCCESSFUL', amount: 2500 });
  assert.equal((await write('removePayoutAccount', { accountNumber: '0123456789', bankCode: '044' })).removed, true);
});

test('a payout held because its account is gone is moved by the seller, which lifts the hold', async () => {
  deal({ status: 'PROCESSING_RELEASE', recipientAccountNumber: '1111111111', recipientBankCode: '058', payoutHold: true, payoutHoldReason: 'PAYOUT_FAILED' });
  const ctx = await write('agreementContext', { ids: ['a'] });
  assert.equal(ctx.a.payoutAccountMissing, true, 'the app is told so it can offer “Use another account”');
  assert.equal((await write('agreementContext', { ids: ['a'] }, 'buyer')).a.payoutAccountMissing, false);
  const out = await write('useAnotherPayoutAccount', { agreementId: 'a', accountNumber: '0123456789', bankCode: '044' });
  assert.equal(out.holdLifted, true);
  assert.equal(db.table('Agreement').get('a')!.payoutHold, false);
});

test('“Paid to”: both sides of a deal see the seller’s bank, account name and last four digits, never the number', async () => {
  deal({ status: 'IN_PROGRESS', recipientAccountNumber: '0123456789', recipientBankCode: '044' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '044', userId: 'seller', accountName: 'Ada Okafor', bankName: 'Access Bank' });
  for (const who of ['seller', 'buyer']) {
    const ctx = await write('agreementContext', { ids: ['a'] }, who);
    assert.deepEqual(ctx.a.payee, { bankName: 'Access Bank', accountName: 'Ada Okafor', last4: '6789' }, who);
    assert.ok(!JSON.stringify(ctx).includes('0123456789'), 'the full account number never leaves the server');
  }
  // A seller who has not added a bank yet: nothing to show, and no error.
  deal({ status: 'AWAITING_FUNDING', recipientAccountNumber: 'PENDING', recipientBankCode: 'PENDING' });
  assert.equal((await write('agreementContext', { ids: ['a'] }, 'buyer')).a.payee, null);
});

test('a transfer that failed for another reason keeps its hold for staff when the account still exists', async () => {
  deal({ status: 'PROCESSING_RELEASE', recipientAccountNumber: '0123456789', recipientBankCode: '044', payoutHold: true, payoutHoldReason: 'PAYOUT_FAILED' });
  assert.equal((await write('agreementContext', { ids: ['a'] })).a.payoutAccountMissing, false);
  const out = await write('useAnotherPayoutAccount', { agreementId: 'a', accountNumber: '0123456789', bankCode: '044' });
  assert.equal(out.holdLifted, false);
  assert.equal(db.table('Agreement').get('a')!.payoutHold, true);
});

test('adding a bank account checks the bank’s own name with the same rule payouts use', async () => {
  installFlutterwave({ charges: {} });
  const provider = globalThis.fetch;
  globalThis.fetch = (async (url: string, init?: RequestInit) => {
    if (!String(url).includes('/banks/account-resolve')) return provider(url, init);
    const no = JSON.parse(String(init?.body)).account.number;
    return new Response(JSON.stringify({ data: { account_name: no === '0123456789' ? 'OKAFOR ADA CHIOMA' : 'GRACE BELLO' } }));
  }) as typeof fetch;
  try {
    assert.equal((await write('checkPayoutAccount', { accountNumber: '0123456789', bankCode: '044' })).ok, true);
    const other = await write('checkPayoutAccount', { accountNumber: '0987654321', bankCode: '058' });
    assert.equal(other.ok, false);
    assert.equal(other.bankName, null, 'a stranger’s name is never shown');
    assert.equal(other.expected, 'Ada Okafor');
  } finally { globalThis.fetch = provider; }
});

test('limits count the item price only: delivery passes through to the courier', async () => {
  // ₦2,500 wig + ₦2,000 courier: only ₦2,500 is held and counted.
  const a = { id: 'w1', senderId: 'buyer', recipientId: 'seller', amount: 4500, deliveryFee: 2000, deliveryFeeState: 'QUOTED' };
  await updateVolume(a, 'reserve', storeFromDb());
  assert.equal(db.table('User').get('buyer')!.reservedVolume, 2500);
  await updateVolume(a, 'count', storeFromDb());
  assert.equal(db.table('User').get('buyer')!.lifetimeVolume, 2500);
  // A buyer who has used ₦48,000 of today's ₦50,000 is told when creating the deal, not at the pay step days later.
  db.seed('VolumeLedger', { id: dayRowId('buyer'), userId: 'buyer', agreementId: `DAY#${lagosDay()}`, amount: 48000, status: 'COUNTED' });
  await assert.rejects(write('createAgreement', { agreement: { initiatorRole: 'SENDER', amount: 2500, currency: 'NGN', disbursementType: 'ONE_TIME', category: 'physical_goods', description: 'Wig', expectedReleaseDate: '2030-01-01', recipientAccountNumber: 'PENDING', recipientBankCode: 'PENDING' } }, 'buyer'), /LIMIT_EXCEEDED/);
});

/** The volume store over the fake tables, as the stream handler uses DynamoDB. */
function storeFromDb() {
  return {
    getUser: async (id: string) => db.table('User').get(id) ?? null,
    getLedger: async (id: string) => db.table('VolumeLedger').get(id) ?? null,
    commit: async (changes: any[]) => {
      for (const c of changes) { db.seed('User', c.nextUser); db.seed('VolumeLedger', c.nextLedger); if (c.day) db.seed('VolumeLedger', c.day.next); }
      return true;
    },
  } as any;
}
