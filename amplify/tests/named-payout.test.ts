import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { namedPayout, acceptBuyerInvitation } = await import('../functions/shared/cancel');
const code = 'ABCD-EFGH-JKLM';
const deal = (extra: Record<string, unknown> = {}) => db.seed('Agreement', {
  id: 'a', shortCode: code, initiatorId: 'buyer', senderId: 'buyer', initiatorRole: 'SENDER', status: 'AWAITING_RECIPIENT',
  amount: 5000, currency: 'NGN', participants: ['buyer'], payoutLocked: true, expectedRecipientName: 'ADA OKAFOR',
  recipientAccountNumber: '0123456789', recipientBankCode: '058', ...extra,
});
beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'seller', firstName: 'Ada', lastName: 'Okafor', phoneNumber: '+2348030000001', kycTier: 'PHONE', lifetimeVolume: 0 });
  db.seed('User', { id: 'other', firstName: 'Bola', lastName: 'Bello', phoneNumber: '+2348030000002', kycTier: 'PHONE', lifetimeVolume: 0 });
});

test('the invited seller is told which account the deal pays into, never the full number', async () => {
  deal();
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', currency: 'NGN', accountName: 'Ada Okafor', userId: 'seller' });
  const r: any = await namedPayout(db.client(), 'seller', { shortCode: code });
  assert.deepEqual(r, { locked: true, bankCode: '058', last4: '6789', accountName: 'ADA OKAFOR' });
  assert.ok(!JSON.stringify(r).includes('0123456789'));
});

test('anyone who has not saved the named account gets the bank and last four only, never the account holder’s name', async () => {
  deal();
  assert.deepEqual(await namedPayout(db.client(), 'other', { shortCode: code }), { locked: true, bankCode: '058', last4: '6789', accountName: null });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', currency: 'NGN', accountName: 'Ada Okafor', userId: 'seller' });
  assert.equal((await namedPayout(db.client(), 'other', { shortCode: code }) as any).accountName, null);
});

test('a deal that is not pay-to-a-bank-account, is already accepted, or is the caller’s own says nothing', async () => {
  deal({ payoutLocked: false });
  assert.deepEqual(await namedPayout(db.client(), 'seller', { shortCode: code }), { locked: false });
  db.tables.clear(); deal({ acceptedAt: new Date().toISOString() });
  assert.deepEqual(await namedPayout(db.client(), 'seller', { shortCode: code }), { locked: false });
  db.tables.clear(); deal({ status: 'AWAITING_FUNDING' });
  assert.deepEqual(await namedPayout(db.client(), 'seller', { shortCode: code }), { locked: false });
  db.tables.clear(); deal();
  assert.deepEqual(await namedPayout(db.client(), 'buyer', { shortCode: code }), { locked: false });
  assert.deepEqual(await namedPayout(db.client(), 'seller', { shortCode: 'ZZZZ-ZZZZ-ZZZZ' }), { locked: false });
});

test('a deal locked to a phone number names the account only to that number', async () => {
  deal({ linkLocked: true, invitedPhone: '+2348030000001' });
  assert.equal((await namedPayout(db.client(), 'seller', { shortCode: code }) as any).last4, '6789');
  assert.deepEqual(await namedPayout(db.client(), 'other', { shortCode: code }), { locked: true });
});

test('reading the named account changes nothing, and a different account is still refused', async () => {
  deal();
  const before = structuredClone(db.table('Agreement').get('a'));
  await namedPayout(db.client(), 'seller', { shortCode: code });
  assert.deepEqual(db.table('Agreement').get('a'), before);
  db.seed('PayoutDestination', { accountNumber: '9999999999', bankCode: '044', currency: 'NGN', accountName: 'Ada Okafor', userId: 'seller' });
  await assert.rejects(acceptBuyerInvitation(db.client(), 'seller', { shortCode: code, payoutAccountNumber: '9999999999', payoutBankCode: '044' }), /PAYOUT_MISMATCH/);
});

test('a badly formed code is refused', async () => {
  await assert.rejects(namedPayout(db.client(), 'seller', { shortCode: 'nope' }), /LINK_UNAVAILABLE/);
});
