import test, { beforeEach, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// A buyer's offer can be forwarded and accepted by whoever it reaches. Accepting still respects the account lock and
// blocks between the two people, and the link preview shows a stranger only the bank and last four digits.
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { acceptBuyerInvitation } = await import('../functions/shared/cancel');
const { lockServices } = await import('../functions/shared/takeover-lock');
const { handler: preview } = await import('../functions/preview-agreement/handler');

const code = 'FWRD-OFFR-TEST';
const request = { shortCode: code, payoutAccountNumber: '0123456789', payoutBankCode: '058' };
let locked: string[] = [];
lockServices.store = { send: async (c: any) => (locked.includes(String(c.input?.Key?.id).replace('LOCK#', '')) ? { Item: { id: c.input.Key.id, lockedAt: Date.now() } } : {}) } as any;

beforeEach(() => {
  db.tables.clear(); locked = [];
  process.env.ACCOUNT_SECURITY_TABLE = 'security';
  db.seed('User', { id: 'buyer', firstName: 'Buyer', lastName: 'Bello' });
  db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Okafor', kycTier: 'PHONE', lifetimeVolume: 0 });
  db.seed('User', { id: 'other', firstName: 'Other', lastName: 'Eze' });
  db.seed('Agreement', { id: 'a', shortCode: code, initiatorId: 'buyer', senderId: 'buyer', initiatorRole: 'SENDER', status: 'AWAITING_RECIPIENT', amount: 1000, currency: 'NGN',
    category: 'physical_goods', description: 'Phone', disbursementType: 'ONE_TIME', participants: ['buyer'], recipientAccountNumber: '0123456789', recipientBankCode: '058',
    linkLocked: true, invitedPhone: '+2348030000001' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', currency: 'NGN', bankName: 'GTBank', accountName: 'Seller Okafor', userId: 'seller' });
});
afterEach(() => { delete process.env.ACCOUNT_SECURITY_TABLE; delete process.env.TAKEOVER_LOCK_ENABLED; });

test('a locked account cannot accept a forwarded offer', async () => {
  locked = ['seller'];
  const before = structuredClone(db.table('Agreement').get('a'));
  await assert.rejects(acceptBuyerInvitation(db.client(), 'seller', request), /ACCOUNT_LOCKED/);
  assert.deepEqual(db.table('Agreement').get('a'), before);
  locked = [];
  assert.equal((await acceptBuyerInvitation(db.client(), 'seller', request)).accepted, true);
});

test('where the lock is switched off, a stored lock does not stop the acceptance', async () => {
  process.env.TAKEOVER_LOCK_ENABLED = 'false';
  locked = ['seller'];
  assert.equal((await acceptBuyerInvitation(db.client(), 'seller', request)).accepted, true);
});

test('a forwarded offer cannot be accepted by someone the buyer blocked, or who blocked the buyer', async () => {
  for (const id of ['buyer_seller', 'seller_buyer']) {
    db.table('UserBlock').clear();
    db.seed('UserBlock', { id, blockerId: id.split('_')[0], blockedId: id.split('_')[1] });
    await assert.rejects(acceptBuyerInvitation(db.client(), 'seller', request), /BLOCKED/);
    assert.equal(db.table('Agreement').get('a')!.recipientId, undefined);
  }
});

test('the preview shows a stranger the bank and last four digits, never the name on the account', async () => {
  const seen: any = await preview({ arguments: { shortCode: code }, identity: { sub: 'other' } } as any, {} as any, () => {});
  assert.equal(seen.isInvitee, true, 'a forwarded offer opens for anyone signed in');
  assert.equal(seen.recipientBankName, 'GTBank');
  assert.equal(seen.recipientAccountNumber, '••••6789');
  assert.equal(seen.recipientAccountName, null);
  const own: any = await preview({ arguments: { shortCode: code }, identity: { sub: 'buyer' } } as any, {} as any, () => {});
  assert.equal(own.recipientAccountName, 'Seller Okafor', 'the buyer who made the deal still sees it');
});
