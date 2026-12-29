import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';

// Bank-account squatting. Bola saves Ada's account number first. Payouts were safe (they go only to an account in the
// payee's verified name) but Ada could not add her own account. Now the bank's own name decides: the account is Ada's.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
// The sign-in service knows only Bola's password, which closing an account now asks for.
const BOLA_PASSWORD = 'Bola-closes-2026';
(CognitoIdentityProviderClient.prototype as any).send = async (command: any) => {
  if (command.constructor.name === 'InitiateAuthCommand') {
    if (command.input.AuthParameters.PASSWORD === BOLA_PASSWORD) return { AuthenticationResult: { AccessToken: 'token' } };
    const e = new Error('Incorrect username or password.'); e.name = 'NotAuthorizedException'; throw e;
  }
  if (command.constructor.name === 'ListUsersCommand' && command.input.Filter === 'sub = "bola"') return { Users: [{ Username: 'bola-login' }] };
  return { Users: [] };
};
const { handler: clientWrite } = await import('../functions/client-write/handler');
const { handler: accountAction } = await import('../functions/account-action/handler');

const ADA_ACCOUNT = { accountNumber: '0123456789', bankCode: '044' };
const write = async (action: string, input: any, sub = 'ada') =>
  JSON.parse(await clientWrite({ identity: { sub }, arguments: { action, input: JSON.stringify(input) } } as any) as string);
const add = (sub = 'ada', account = ADA_ACCOUNT) => write('addPayoutAccount', { ...account, bankName: 'Access Bank' }, sub);
const held = () => db.table('PayoutDestination').get(ADA_ACCOUNT.accountNumber + ADA_ACCOUNT.bankCode)!;

beforeEach(() => {
  db.tables.clear();
  installFlutterwave({ accountName: 'OKAFOR ADA CHIOMA' });
  db.seed('User', { id: 'ada', firstName: 'Ada', lastName: 'Okafor', legalFirstName: 'Ada', legalLastName: 'Okafor', nameLocked: true, kycTier: 'NIN', accountStatus: 'ACTIVE' });
  db.seed('User', { id: 'bola', firstName: 'Bola', lastName: 'Bello', legalFirstName: 'Bola', legalLastName: 'Bello', nameLocked: true, kycTier: 'NIN', accountStatus: 'ACTIVE' });
  db.seed('PayoutDestination', { ...ADA_ACCOUNT, userId: 'bola', bankName: 'Access Bank', accountName: 'Bola Bello', currency: 'NGN', createdAt: '2026-11-01T00:00:00Z' });
});

test('the real owner takes back an account someone else saved first, and the holder is told', async () => {
  const out = await add();
  assert.equal(out.accountNumber, ADA_ACCOUNT.accountNumber);
  assert.equal(held().userId, 'ada');
  assert.equal(held().accountName, 'OKAFOR ADA CHIOMA');
  // New to Ada, so its first payout waits like any new bank.
  assert.ok(Date.parse(db.table('User').get('ada')!.firstPayoutHoldUntil) > Date.now());
  const told = db.rows('Activity').filter(a => a.userId === 'bola');
  assert.equal(told.length, 1);
  assert.match(told[0].supportingText, /Access Bank ••6789 was removed from your Cleer account/);
});

test('the holder’s main bank choice is cleared when the account goes', async () => {
  db.seed('MainPayout', { id: 'bola', userId: 'bola', ...ADA_ACCOUNT });
  await add();
  assert.equal(db.table('MainPayout').get('bola'), undefined);
});

test('an account in the holder’s own name stays with them', async () => {
  installFlutterwave({ accountName: 'BELLO BOLA' });
  db.seed('User', { id: 'twin', firstName: 'Bola', lastName: 'Bello', legalFirstName: 'Bola', legalLastName: 'Bello', nameLocked: true, kycTier: 'NIN', accountStatus: 'ACTIVE' });
  await assert.rejects(add('twin'), /BANK_ACCOUNT_ALREADY_LINKED/);
  assert.equal(held().userId, 'bola');
});

test('a name staff accepted for the holder keeps the account with them', async () => {
  db.seed('PayoutDestination', { ...held(), nameAcceptedName: 'OKAFOR ADA CHIOMA' });
  await assert.rejects(add(), /BANK_ACCOUNT_ALREADY_LINKED/);
  assert.equal(held().userId, 'bola');
});

test('only a verified name can take an account back', async () => {
  db.seed('User', { ...db.table('User').get('ada'), nameLocked: false });
  await assert.rejects(add(), /BANK_ACCOUNT_ALREADY_LINKED/);
  assert.equal(held().userId, 'bola');
});

test('never while a deal of the holder’s still pays into it, or a payout to it is on its way', async () => {
  db.seed('Agreement', { id: 'd1', recipientId: 'bola', senderId: 'buyer', status: 'IN_PROGRESS', amount: 5000, currency: 'NGN', ...{ recipientAccountNumber: ADA_ACCOUNT.accountNumber, recipientBankCode: ADA_ACCOUNT.bankCode } });
  await assert.rejects(add(), /BANK_ACCOUNT_BUSY/);
  assert.equal(held().userId, 'bola');
  db.tables.get('Agreement')!.clear();
  db.seed('Payout', { id: 'p1', status: 'PENDING', agreementId: 'old', recipientAccountNumber: ADA_ACCOUNT.accountNumber, recipientBankCode: ADA_ACCOUNT.bankCode, createdAt: '2026-12-01T00:00:00Z' });
  await assert.rejects(add(), /BANK_ACCOUNT_BUSY/);
  assert.equal(held().userId, 'bola');
  assert.equal(db.rows('Activity').length, 0, 'nobody is told of a change that did not happen');
});

test('an account not in the caller’s own name is refused, held or not', async () => {
  installFlutterwave({ accountName: 'GRACE BELLO' });
  await assert.rejects(add(), /PAYOUT_NAME_MISMATCH/);
  await assert.rejects(add('ada', { accountNumber: '2222222222', bankCode: '057' }), /PAYOUT_NAME_MISMATCH/);
  assert.equal(db.table('PayoutDestination').get('2222222222057'), undefined);
});

test('a free account is saved for the caller in the bank’s name, and saving it again changes nothing', async () => {
  const fresh = { accountNumber: '3333333333', bankCode: '058' };
  const out = await add('ada', fresh);
  assert.equal(out.accountName, 'OKAFOR ADA CHIOMA');
  assert.equal(db.table('PayoutDestination').get('3333333333058')!.userId, 'ada');
  assert.deepEqual(await add('ada', fresh), out);
});

test('closing an account releases its bank accounts, so their owner can add them elsewhere', async () => {
  db.seed('MainPayout', { id: 'bola', userId: 'bola', ...ADA_ACCOUNT });
  const closed = JSON.parse(await accountAction({ identity: { sub: 'bola' }, arguments: { action: 'close', payload: { password: BOLA_PASSWORD } } } as any, {} as any, () => undefined) as string);
  assert.equal(closed.ok, true);
  assert.equal(db.table('User').get('bola')!.accountStatus, 'CLOSED');
  assert.equal(held(), undefined);
  assert.equal(db.table('MainPayout').get('bola'), undefined);
  await add();
  assert.equal(held().userId, 'ada');
});

test('an account closed earlier, still holding a bank account, holds nothing against its owner', async () => {
  db.seed('User', { ...db.table('User').get('bola'), accountStatus: 'CLOSED' });
  installFlutterwave({ accountName: 'BELLO BOLA' });
  // Even in the old holder's name: a closed account keeps no bank accounts. Here a Bola Bello who is verified takes it.
  db.seed('User', { id: 'bola-new', firstName: 'Bola', lastName: 'Bello', legalFirstName: 'Bola', legalLastName: 'Bello', nameLocked: true, kycTier: 'NIN', accountStatus: 'ACTIVE' });
  await add('bola-new');
  assert.equal(held().userId, 'bola-new');
});
