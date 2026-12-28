import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { FakeDb } from '../test-support/fake-backend';
import { alertContactChange, approvePhoneChange, contactChanges, emailChangeRequest, CONTACT_CHANGE_HOLD_MS, PHONE_CHANGE_APPROVAL_MS, phoneChangeApproved, requirePhoneChangeApproval } from '../functions/shared/contact-change';
import { abroadCodesOn, bindAbroadCodesEmail, securitySettings, setAbroadCodes } from '../functions/shared/account-preferences';

const db = new FakeDb(), client = db.client();
(globalThis as any).__fakeClient = client;
const { handler: write } = await import('../functions/client-write/handler');

/** A table that keeps what it is given, like the account security table. */
function table() {
  const rows = new Map<string, any>();
  return { rows, send: async (command: any) => {
    const input = command.input;
    const kind = command.constructor.name;
    if (kind === 'PutCommand') { rows.set(input.Item.id, input.Item); return {}; }
    if (kind === 'DeleteCommand') { rows.delete(input.Key.id); return {}; }
    return { Item: rows.get(input.Key.id) };
  } };
}
const T = 'security-table';
const NOW = Date.parse('2026-12-28T10:00:00Z');
const OLD = '+2348030000001', NEW = '+2348039999999';
/** Cognito as the SMS sender sees it: the account still holds `current` while a new number waits to be confirmed. */
const cognitoWith = (current: string) => ({ send: async () => ({ UserAttributes: [{ Name: 'phone_number', Value: current }] }) });
const smsEvent = (trigger: string) => ({ triggerSource: trigger, userPoolId: 'pool', userName: 'u1', request: { userAttributes: { sub: 'u1' } } });

beforeEach(() => { db.tables.clear(); });

test('a code to a new number needs the owner’s approval for that number', async () => {
  const store = table();
  const deps = { cognito: cognitoWith(OLD), store, table: T, nowMs: NOW };
  await assert.rejects(requirePhoneChangeApproval(smsEvent('CustomSMSSender_UpdateUserAttribute'), NEW, deps), /PHONE_CHANGE_NEEDS_PASSWORD/);
  await assert.rejects(requirePhoneChangeApproval(smsEvent('CustomSMSSender_VerifyUserAttribute'), NEW, deps), /PHONE_CHANGE_NEEDS_PASSWORD/, 'a resend to the new number too');

  await approvePhoneChange('u1', NEW, store, T, NOW);
  await requirePhoneChangeApproval(smsEvent('CustomSMSSender_UpdateUserAttribute'), NEW, deps);
  await requirePhoneChangeApproval(smsEvent('CustomSMSSender_VerifyUserAttribute'), NEW, deps);
  await assert.rejects(requirePhoneChangeApproval(smsEvent('CustomSMSSender_UpdateUserAttribute'), '+2348031111111', deps), /PHONE_CHANGE_NEEDS_PASSWORD/, 'only the number approved');
  await assert.rejects(requirePhoneChangeApproval(smsEvent('CustomSMSSender_UpdateUserAttribute'), NEW, { ...deps, nowMs: NOW + PHONE_CHANGE_APPROVAL_MS + 1 }), /PHONE_CHANGE_NEEDS_PASSWORD/, 'for 15 minutes');
  assert.equal(await phoneChangeApproved('u2', NEW, store, T, NOW), false, 'one account’s approval is its own');
});

test('codes to the account’s own number need no approval', async () => {
  const deps = { cognito: cognitoWith(OLD), store: table(), table: T, nowMs: NOW };
  // A password change's code, and an email sign-up confirming the number it gave.
  await requirePhoneChangeApproval(smsEvent('CustomSMSSender_VerifyUserAttribute'), OLD, deps);
  for (const trigger of ['CustomSMSSender_SignUp', 'CustomSMSSender_ForgotPassword', 'CustomSMSSender_Authentication', 'CustomSMSSender_ResendCode']) {
    await requirePhoneChangeApproval(smsEvent(trigger), NEW, deps);
  }
});

test('an approval needs a real number', async () => {
  await assert.rejects(approvePhoneChange('u1', '0803', table(), T, NOW), /INVALID_PHONE/);
  await assert.rejects(approvePhoneChange('u1', NEW, table(), undefined as any, NOW), /UNAVAILABLE/);
});

test('the SMS sender checks the approval and reads the security table it has', () => {
  const src = readFileSync(new URL('../functions/cognito-custom-sms/handler.ts', import.meta.url), 'utf8');
  assert.match(src, /requirePhoneChangeApproval\(event, phone, \{ cognito, table: process\.env\.OTP_LIMIT_TABLE \}\)/);
  assert.match(src, /abroadCodesOn\(attrs\.sub!, undefined, process\.env\.OTP_LIMIT_TABLE, attrs\.email\)/);
  const auth = readFileSync(new URL('../auth/resource.ts', import.meta.url), 'utf8');
  assert.match(auth, /accountRecovery: 'PHONE_WITHOUT_MFA_AND_EMAIL'/, 'resets go to the phone first');
});

test('codes when abroad go only to the email verified when it was turned on', async () => {
  const store = table();
  await setAbroadCodes({ email: 'ada@example.com', isEmailVerified: true }, 'u1', true, store, T);
  assert.equal(await abroadCodesOn('u1', store, T, 'Ada@Example.com'), true);
  assert.equal(await abroadCodesOn('u1', store, T, 'thief@example.com'), false);
  assert.equal((await securitySettings({ email: 'thief@example.com', isEmailVerified: true }, 'u1', store, T)).abroadCodes, false, 'the switch reads as off');
  store.rows.set('CODESEMAIL#u2', { id: 'CODESEMAIL#u2', on: true, at: NOW });
  assert.equal(await abroadCodesOn('u2', store, T, 'ada@example.com'), false, 'a setting saved before the email was kept sends nothing');
});

test('changes are only to contacts the account already had', () => {
  assert.deepEqual(contactChanges({ phoneNumber: OLD, email: null }, { email: 'ada@example.com', isEmailVerified: true }), [], 'a first email is not a change');
  assert.deepEqual(contactChanges({ phoneNumber: OLD, email: 'a@x.com' }, { phoneNumber: NEW, email: 'b@x.com' }).map(c => c.kind), ['PHONE', 'EMAIL']);
  assert.deepEqual(contactChanges({ phoneNumber: OLD, email: 'a@x.com' }, { isPhoneVerified: true }), []);
});

test('a change tells the old number and old email, and holds payouts a day', async () => {
  db.seed('User', { id: 'u1', phoneNumber: OLD, email: 'a@x.com' });
  const texts: string[][] = [], mails: string[][] = [];
  const before = db.table('User').get('u1')!;
  await alertContactChange(client, 'u1', before, contactChanges(before, { email: 'thief@x.com' }),
    { sms: async (p, t) => { texts.push([p, t]); }, email: async (to, s, t) => { mails.push([to, s, t]); }, nowMs: NOW });
  assert.equal(texts[0][0], OLD);
  assert.match(texts[0][1], /email changed to t•••@x\.com/);
  assert.doesNotMatch(texts[0][1], /thief/, 'the new address is masked');
  assert.equal(mails[0][0], 'a@x.com');
  assert.equal(db.table('User').get('u1')!.firstPayoutHoldUntil, new Date(NOW + CONTACT_CHANGE_HOLD_MS).toISOString());
  assert.ok([...db.table('Activity').values()].some((a: any) => a.userId === 'u1' && a.heading === 'Your contact details changed'));
});

test('syncProfile alerts when Cognito shows a changed email, and holds payouts', async () => {
  const claims = { given_name: 'Ada', family_name: 'Obi', phone_number: OLD, phone_number_verified: true, email: 'ada@example.com', email_verified: true };
  const sync = (c: Record<string, unknown>) => write({ identity: { sub: 'u1', claims: { sub: 'u1', ...c } },
    arguments: { action: 'syncProfile', input: JSON.stringify({ identityId: 'eu-west-1:00000001-1111-4111-8111-111111111111' }) } });
  await sync(claims);
  assert.equal(db.table('User').get('u1')!.firstPayoutHoldUntil ?? null, null, 'a new profile is not a change');
  await sync({ ...claims, email: 'thief@example.com' });
  const user = db.table('User').get('u1')!;
  assert.equal(user.email, 'thief@example.com');
  assert.ok(Date.parse(user.firstPayoutHoldUntil) > Date.now() + CONTACT_CHANGE_HOLD_MS - 60_000, 'payouts wait a day');
  assert.ok([...db.table('Activity').values()].some((a: any) => a.userId === 'u1' && /email changed to t•••@example\.com/.test(a.supportingText ?? '')));
});

test('an email change is caught the moment it is asked for, with the old contacts to tell', async () => {
  const cognito = { send: async () => ({ UserAttributes: [
    { Name: 'email', Value: 'ada@example.com' }, { Name: 'email_verified', Value: 'true' },
    { Name: 'phone_number', Value: OLD }, { Name: 'phone_number_verified', Value: 'true' }] }) };
  const ev = (trigger: string, email: string) => ({ triggerSource: trigger, userPoolId: 'pool', userName: 'u1', request: { userAttributes: { sub: 'u1', email } } });
  assert.deepEqual(await emailChangeRequest(ev('CustomMessage_UpdateUserAttribute', 'thief@example.com'), cognito),
    { oldEmail: 'ada@example.com', oldPhone: OLD, newEmail: 'thief@example.com' });
  assert.equal(await emailChangeRequest(ev('CustomMessage_UpdateUserAttribute', 'ADA@example.com'), cognito), null, 'the same address is no change');
  assert.equal(await emailChangeRequest(ev('CustomMessage_ForgotPassword', 'thief@example.com'), cognito), null);
  assert.equal(await emailChangeRequest(ev('CustomMessage_VerifyUserAttribute', 'thief@example.com'), cognito), null, 'a resend is not told twice');
});

test('the SMS sender is also the message trigger, and never stops Cognito’s message', () => {
  const src = readFileSync(new URL('../functions/cognito-custom-sms/handler.ts', import.meta.url), 'utf8');
  assert.match(src, /startsWith\('CustomMessage_'\)\) \{ await alertEmailChange\(event\); return event; \}/);
  const auth = readFileSync(new URL('../auth/resource.ts', import.meta.url), 'utf8');
  assert.match(auth, /customMessage: cognitoCustomSms/);
});

test('codes when abroad saved before the email was kept are tied to the profile’s email, once', async () => {
  const store = table();
  store.rows.set('CODESEMAIL#u1', { id: 'CODESEMAIL#u1', on: true, at: NOW });
  assert.equal(await bindAbroadCodesEmail('u1', 'ada@example.com', store, T), true);
  assert.equal(await abroadCodesOn('u1', store, T, 'ada@example.com'), true);
  assert.equal(await bindAbroadCodesEmail('u1', 'thief@example.com', store, T), false, 'an email already kept is never replaced');
  assert.equal(await abroadCodesOn('u1', store, T, 'thief@example.com'), false);
  assert.equal(await bindAbroadCodesEmail('u2', 'ada@example.com', store, T), false, 'nothing to tie when it is off');
});

test('syncProfile ties the setting only while the email is unchanged, and ends it when the email changes', () => {
  const src = readFileSync(new URL('../functions/client-write/handler.ts', import.meta.url), 'utf8');
  assert.match(src, /if \(!\('email' in patch\) && profile\.email && profile\.isEmailVerified\) await bindAbroadCodesEmail\(sub, profile\.email\)/);
  assert.match(src, /if \(changes\.some\(c => c\.kind === 'EMAIL'\)\) await setAbroadCodes\(null, sub, false\)/);
  const res = readFileSync(new URL('../functions/client-write/resource.ts', import.meta.url), 'utf8');
  assert.doesNotMatch(res, /TERMII|NOTIFICATION_FROM_EMAIL/, 'client-write stays clear of the 4 KB settings cap');
});
