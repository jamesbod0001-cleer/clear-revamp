import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// Moving a deal's payout to another saved account used to need nothing but a signed-in app: no PIN, no password. A
// stolen sign-in could point a deal's money at another account. It now needs the same PIN (or password) as a release.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler: clientWrite } = await import('../functions/client-write/handler');
const { hashPin } = await import('../functions/shared/pin');

const PIN = '135790';
const write = async (action: string, input: any) =>
  JSON.parse(await clientWrite({ identity: { sub: 'seller' }, arguments: { action, input: JSON.stringify(input) } } as any) as string);
const deal = () => db.table('Agreement').get('a')!;

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'seller', firstName: 'Ada', lastName: 'Okafor', kycTier: 'NIN', accountStatus: 'ACTIVE' });
  db.seed('UserPin', { id: 'seller', hash: hashPin(PIN), attempts: 0 });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '044', userId: 'seller', accountName: 'Ada Okafor' });
  db.seed('PayoutDestination', { accountNumber: '2222222222', bankCode: '057', userId: 'seller', accountName: 'Ada Okafor' });
  db.seed('Agreement', { id: 'a', recipientId: 'seller', senderId: 'buyer', participants: ['buyer', 'seller'], status: 'IN_PROGRESS', amount: 900_000, currency: 'NGN',
    recipientAccountNumber: '0123456789', recipientBankCode: '044' });
});

test('“Use another account” on a deal needs the PIN', async () => {
  const move = { agreementId: 'a', accountNumber: '2222222222', bankCode: '057' };
  await assert.rejects(write('useAnotherPayoutAccount', move), /PIN_REQUIRED/);
  await assert.rejects(write('useAnotherPayoutAccount', { ...move, pin: '000000' }), /PIN_WRONG/);
  assert.equal(deal().recipientAccountNumber, '0123456789');
  await write('useAnotherPayoutAccount', { ...move, pin: PIN });
  assert.equal(deal().recipientAccountNumber, '2222222222');
});

test('moving deals off an account being removed needs the PIN; nothing moves or goes without it', async () => {
  const remove = { accountNumber: '0123456789', bankCode: '044', moveToAccountNumber: '2222222222', moveToBankCode: '057' };
  await assert.rejects(write('removePayoutAccount', remove), /PIN_REQUIRED/);
  assert.equal(deal().recipientAccountNumber, '0123456789');
  assert.ok(db.table('PayoutDestination').get('0123456789044'));
  assert.equal((await write('removePayoutAccount', { ...remove, pin: PIN })).removed, true);
  assert.equal(deal().recipientAccountNumber, '2222222222');
});

test('removing an account no deal pays into needs no PIN: no money changes where it goes', async () => {
  db.seed('Agreement', { ...deal(), status: 'RELEASED' });
  assert.equal((await write('removePayoutAccount', { accountNumber: '0123456789', bankCode: '044' })).removed, true);
});
