import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { handler } from '../functions/cognito-pre-signup/handler';

/**
 * Oluwaseun's account was opened by email; her phone on it was never verified. Signing up again in the app with her
 * phone and the same email is refused. Staff and the email sign-up create accounts as admin and are left to their
 * own checks.
 */
const PHONE = '+2348035550519', EMAIL = 'oluwaseun@example.com';
const original = CognitoIdentityProviderClient.prototype.send;
test.afterEach(() => { CognitoIdentityProviderClient.prototype.send = original; });

function pool() {
  const asked: string[] = [];
  CognitoIdentityProviderClient.prototype.send = async function (command: any) {
    asked.push(command.input.Username);
    if (command.input.Username === EMAIL) {
      return { Username: 'email-oluwaseun', Enabled: true, UserAttributes: [{ Name: 'email', Value: EMAIL }, { Name: 'email_verified', Value: 'true' },
        { Name: 'phone_number', Value: PHONE }, { Name: 'phone_number_verified', Value: 'false' }] };
    }
    const e = new Error('none'); e.name = 'UserNotFoundException'; throw e;
  } as any;
  return asked;
}
const event = (triggerSource: string, email?: string) =>
  ({ triggerSource, userPoolId: 'pool', request: { userAttributes: { phone_number: PHONE, ...(email ? { email } : {}) } } });

test('an app sign-up whose email already signs in to an account is refused with a code the app reads', async () => {
  pool();
  await assert.rejects(handler(event('PreSignUp_SignUp', EMAIL)), (e: any) => e.message.startsWith('EMAIL_ALREADY_REGISTERED: '));
});

test('an app sign-up with a new email, or none, goes through', async () => {
  pool();
  const ok = event('PreSignUp_SignUp', 'someone.new@example.com');
  assert.equal(await handler(ok), ok);
  const noEmail = event('PreSignUp_SignUp');
  assert.equal(await handler(noEmail), noEmail);
});

test('accounts made as admin are not asked about the email here', async () => {
  const asked = pool();
  const admin = event('PreSignUp_AdminCreateUser', EMAIL);
  assert.equal(await handler(admin), admin);
  assert.deepEqual(asked, [PHONE]);
});

test('an app sign-up on a number that isn’t a SIM-card mobile is refused before Cognito is asked anything', async () => {
  const asked = pool();
  const voip = { triggerSource: 'PreSignUp_SignUp', userPoolId: 'pool', request: { userAttributes: { phone_number: '+445612345678' } } };
  await assert.rejects(handler(voip), (e: any) => e.message.startsWith('NUMBER_NOT_MOBILE: '));
  const fake = { ...voip, request: { userAttributes: { phone_number: '+23412345678' } } };
  await assert.rejects(handler(fake), (e: any) => e.message.startsWith('NUMBER_INVALID: '));
  assert.deepEqual(asked, []);
});

/**
 * Chidi tapped "Sign up" three times on his own number without typing the code: three waiting sign-ups. His fourth
 * replaces them, so the number has one sign-up waiting. Amaka's confirmed account is never touched.
 */
test('a new app sign-up replaces earlier sign-ups on the number that never proved it, and nothing else', async () => {
  const deleted: string[] = [];
  let filter = '';
  const user = (Username: string, UserStatus: string, verified?: boolean) => ({ Username, UserStatus,
    Attributes: [{ Name: 'phone_number', Value: PHONE }, ...(verified == null ? [] : [{ Name: 'phone_number_verified', Value: String(verified) }])] });
  CognitoIdentityProviderClient.prototype.send = async function (command: any) {
    const kind = command.constructor.name;
    if (kind === 'ListUsersCommand') {
      filter = command.input.Filter;
      return { Users: [user('wait-1', 'UNCONFIRMED'), user('wait-2', 'UNCONFIRMED', false), user('odd', 'UNCONFIRMED', true),
        user('amaka', 'CONFIRMED', false), user('reset', 'RESET_REQUIRED')] };
    }
    if (kind === 'AdminDeleteUserCommand') { deleted.push(command.input.Username); return {}; }
    const e = new Error('none'); e.name = 'UserNotFoundException'; throw e;
  } as any;
  const ok = event('PreSignUp_SignUp');
  assert.equal(await handler(ok), ok);
  assert.equal(filter, `phone_number = "${PHONE}"`);
  assert.deepEqual(deleted, ['wait-1', 'wait-2']);
});

test('the sign-up still goes ahead when the clear-out fails', async () => {
  CognitoIdentityProviderClient.prototype.send = async function (command: any) {
    if (command.constructor.name === 'ListUsersCommand') { const e = new Error('denied'); e.name = 'AccessDeniedException'; throw e; }
    const e = new Error('none'); e.name = 'UserNotFoundException'; throw e;
  } as any;
  const ok = event('PreSignUp_SignUp');
  assert.equal(await handler(ok), ok);
});

test('accounts made as admin never clear out other sign-ups', async () => {
  const kinds: string[] = [];
  CognitoIdentityProviderClient.prototype.send = async function (command: any) {
    kinds.push(command.constructor.name);
    const e = new Error('none'); e.name = 'UserNotFoundException'; throw e;
  } as any;
  await handler(event('PreSignUp_AdminCreateUser'));
  assert.ok(!kinds.includes('ListUsersCommand') && !kinds.includes('AdminDeleteUserCommand'), kinds.join());
});

test('the sign-up check may list and remove users', () => {
  const backend = readFileSync(new URL('../backend.ts', import.meta.url), 'utf8');
  assert.match(backend, /preSignup\.addToRolePolicy\(new PolicyStatement\(\{ actions: \['cognito-idp:ListUsers', 'cognito-idp:AdminDeleteUser'\]/);
});
