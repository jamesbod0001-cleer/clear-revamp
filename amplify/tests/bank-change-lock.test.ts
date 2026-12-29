import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';

// The bank-change lock (takeover-lock.ts) used to be a question only the app asked before saving a bank straight to
// the database. An app that skipped it, or carried on when the question failed, added the bank anyway. Now the server
// asks it again where the bank is added, and a locked account can't move a deal's payout account.

process.env.TAKEOVER_LOCK_ENABLED = 'true';
process.env.ACCOUNT_SECURITY_TABLE = 'security';
process.env.USER_POOL_ID = 'pool';

const H = 3_600_000;
const OLD_PHONE = 'eu-west-1_old-phone', NEW_PHONE = 'eu-west-1_new-phone';
let devices: any[] = [];
(CognitoIdentityProviderClient.prototype as any).send = async (command: any) => {
  const kind = command.constructor.name;
  if (kind === 'ListUsersCommand') return { Users: [{ Username: 'ngozi' }] };
  if (kind === 'AdminListDevicesCommand') return { Devices: devices };
  return {};
};

class Table {
  rows = new Map<string, any>();
  async send(command: any): Promise<any> {
    const kind = command.constructor.name, input = command.input;
    if (kind === 'GetCommand') return { Item: this.rows.get(input.Key.id) };
    if (kind === 'DeleteCommand') { this.rows.delete(input.Key.id); return {}; }
    if (kind === 'UpdateCommand') {
      const row = this.rows.get(input.Key.id);
      if (!row || row.passedUntil !== input.ExpressionAttributeValues[':p']) throw Object.assign(new Error('changed'), { name: 'ConditionalCheckFailedException' });
      delete row.passedUntil;
      return {};
    }
    if (kind === 'PutCommand') {
      if (input.ConditionExpression && this.rows.has(input.Item.id)) throw Object.assign(new Error('exists'), { name: 'ConditionalCheckFailedException' });
      this.rows.set(input.Item.id, { ...input.Item });
      return {};
    }
    throw new Error(`unexpected ${kind}`);
  }
}

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { lockServices } = await import('../functions/shared/takeover-lock');
const { handler: clientWrite } = await import('../functions/client-write/handler');
const { handler: accountAction } = await import('../functions/account-action/handler');
let table = new Table();
lockServices.store = { send: (c: any) => table.send(c) };

const write = async (action: string, input: any, deviceKey: string | null = OLD_PHONE) =>
  JSON.parse(await clientWrite({ identity: { sub: 'ngozi', claims: deviceKey ? { device_key: deviceKey } : {} }, arguments: { action, input: JSON.stringify(input) } } as any) as string);
const ask = async (deviceKey: string | null) =>
  JSON.parse(await accountAction({ identity: { sub: 'ngozi', claims: deviceKey ? { device_key: deviceKey } : {} }, arguments: { action: 'bankChangeGuard', payload: {} } } as any, {} as any, () => undefined) as string);
const NEW_BANK = { accountNumber: '3333333333', bankCode: '058', bankName: 'GTBank' };
const saved = (n = NEW_BANK.accountNumber, b = NEW_BANK.bankCode) => db.table('PayoutDestination').get(n + b);
const device = (key: string, createdMsAgo: number) => ({ DeviceKey: key, DeviceCreateDate: new Date(Date.now() - createdMsAgo), DeviceAttributes: [{ Name: 'device_name', Value: key }] });

beforeEach(() => {
  db.tables.clear();
  table = new Table();
  installFlutterwave({ accountName: 'NGOZI EZE' });
  devices = [device(OLD_PHONE, 90 * 24 * H), device(NEW_PHONE, 5 * 60_000)];
  db.seed('User', { id: 'ngozi', firstName: 'Ngozi', lastName: 'Eze', legalFirstName: 'Ngozi', legalLastName: 'Eze', nameLocked: true, kycTier: 'NIN', accountStatus: 'ACTIVE', phoneNumber: '+2348030000001' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '044', userId: 'ngozi', bankName: 'Access Bank', accountName: 'Ngozi Eze', createdAt: '2026-01-01T00:00:00Z' });
  db.seed('PayoutDestination', { accountNumber: '2222222222', bankCode: '057', userId: 'ngozi', bankName: 'Zenith Bank', accountName: 'Ngozi Eze', createdAt: '2026-06-01T00:00:00Z' });
  db.seed('Agreement', { id: 'a', recipientId: 'ngozi', senderId: 'buyer', participants: ['buyer', 'ngozi'], status: 'IN_PROGRESS', amount: 5000, currency: 'NGN',
    recipientAccountNumber: '0123456789', recipientBankCode: '044' });
});

test('from the phone she has long used, a new bank is added', async () => {
  assert.equal((await write('addPayoutAccount', NEW_BANK)).accountNumber, NEW_BANK.accountNumber);
  assert.equal(saved()!.userId, 'ngozi');
});

test('an app that skips the question, on a brand-new phone, is refused and the account is locked', async () => {
  await assert.rejects(write('addPayoutAccount', NEW_BANK, NEW_PHONE), /ACCOUNT_LOCKED/);
  assert.equal(saved(), undefined);
  assert.ok(table.rows.get('LOCK#ngozi'), 'the lock is set, as if the app had asked');
  // Locked: not even her usual phone adds a bank until she unlocks.
  await assert.rejects(write('addPayoutAccount', NEW_BANK), /ACCOUNT_LOCKED/);
  assert.equal(saved(), undefined);
});

test('a phone that can’t be identified needs the ID check, and a pass lets one bank through', async () => {
  await assert.rejects(write('addPayoutAccount', NEW_BANK, null), /ID_CHECK_REQUIRED/);
  table.rows.set('IDCHECK#ngozi', { id: 'IDCHECK#ngozi', passedUntil: Date.now() + 10 * 60_000 });
  // The app's question only asks: the pass is still there for the change itself.
  assert.equal((await ask(null)).allowed, true);
  assert.ok(table.rows.get('IDCHECK#ngozi').passedUntil);
  await write('addPayoutAccount', NEW_BANK, null);
  assert.equal(saved()!.userId, 'ngozi');
  await assert.rejects(write('addPayoutAccount', { accountNumber: '4444444444', bankCode: '011', bankName: 'First Bank' }, null), /ID_CHECK_REQUIRED/, 'one change per pass');
});

test('a locked account can’t move a deal’s payout to another account, nor move deals off one it removes', async () => {
  table.rows.set('LOCK#ngozi', { id: 'LOCK#ngozi', lockedAt: Date.now(), tried: 'CHANGE_PAYOUT_BANK', deviceKey: NEW_PHONE, deviceName: null, payoutHoldBefore: null });
  await assert.rejects(write('useAnotherPayoutAccount', { agreementId: 'a', accountNumber: '2222222222', bankCode: '057' }), /ACCOUNT_LOCKED/);
  await assert.rejects(write('removePayoutAccount', { accountNumber: '0123456789', bankCode: '044', moveToAccountNumber: '2222222222', moveToBankCode: '057' }), /ACCOUNT_LOCKED/);
  assert.equal(db.table('Agreement').get('a')!.recipientAccountNumber, '0123456789');
  assert.ok(saved('0123456789', '044'));
});
