import { test } from 'node:test';
import assert from 'node:assert/strict';
import { nativeEmailSignup } from './native-email-signup';
import type { EmailSignupPayload } from './email-signup';
const p: EmailSignupPayload = { username: 'email-11111111-1111-4111-8111-111111111111', email: 'test@example.com', phone: '+14695550123', privatePassword: 'Aa!private-server-secret', bootstrapPassword: 'Aa!handoff-after-proof' };
function fixture() {
  let exists = false;
  const values: Record<string, string> = { email: p.email, phone_number: p.phone, email_verified: 'false', phone_number_verified: 'false', 'custom:otp_channel': 'EMAIL' };
  const calls: { name: string; input: any }[] = [];
  const c = { send: async (command: any) => {
    const name = command.constructor.name; calls.push({ name, input: command.input });
    if (name === 'AdminGetUserCommand' && !exists) throw Object.assign(new Error('missing'), { name: 'UserNotFoundException' });
    if (name === 'AdminCreateUserCommand') { exists = true; return {}; }
    if (name === 'InitiateAuthCommand') return { AuthenticationResult: { AccessToken: 'server-only' } };
    if (name === 'GetUserCommand' || name === 'AdminGetUserCommand') return { UserAttributes: Object.entries(values).map(([Name, Value]) => ({ Name, Value })) };
    if (name === 'VerifyUserAttributeCommand') { if (command.input.Code !== '123456') throw Object.assign(new Error('bad code'), { name: 'CodeMismatchException' }); values.email_verified = 'true'; }
    return {};
  } };
  return { n: nativeEmailSignup(c, () => 'pool', () => 'client'), calls, values, existing: () => { exists = true; } };
}
test('Cognito native email flow suppresses invitations and never verifies a phone administratively', async () => {
  const f = fixture(); assert.equal(await f.n.provision(p), 'server-only');
  const create = f.calls.find(c => c.name === 'AdminCreateUserCommand')!.input;
  assert.equal(create.MessageAction, 'SUPPRESS'); assert.equal(create.ForceAliasCreation, false);
  const a = Object.fromEntries(create.UserAttributes.map((v: any) => [v.Name, v.Value]));
  assert.equal(a.email_verified, 'false'); assert.equal(a.phone_number_verified, 'false');
  await f.n.sendCode('server-only');
  assert.equal(f.calls.find(c => c.name === 'GetUserAttributeVerificationCodeCommand')!.input.AttributeName, 'email');
  await assert.rejects(f.n.handoff(p.username, p.bootstrapPassword), /SIGNUP_EMAIL_UNVERIFIED/);
  await assert.rejects(f.n.verifyEmail('server-only', p.email, '000000'), /bad code/);
  await f.n.verifyEmail('server-only', p.email, '123456');
  await f.n.handoff(p.username, p.bootstrapPassword);
  assert.equal(f.values.phone_number_verified, 'false');
  assert.ok(!f.calls.some(c => c.name === 'AdminUpdateUserAttributesCommand' || c.name === 'AdminConfirmSignUpCommand'));
});
test('native flow cannot reset an arbitrary existing username or reuse a verified account', async () => {
  const f = fixture();
  await assert.rejects(f.n.provision({ ...p, username: 'admin' }), /SIGNUP_SESSION_EXPIRED/);
  assert.equal(f.calls.length, 0);
  f.existing(); f.values.email_verified = 'true';
  await assert.rejects(f.n.provision(p), /SIGNUP_SESSION_EXPIRED/);
  assert.ok(!f.calls.some(c => c.name === 'AdminSetUserPasswordCommand'));
});
test('cleanup preserves verified accounts and deletes only this expired unverified enrollment identity', async () => {
  const f = fixture(); f.existing(); f.values.email_verified = 'true';
  await f.n.cleanup(p); assert.ok(!f.calls.some(c => c.name === 'AdminDeleteUserCommand'));
  f.values.email_verified = 'false'; await f.n.cleanup({ ...p, email: 'other@example.com' });
  assert.ok(!f.calls.some(c => c.name === 'AdminDeleteUserCommand'));
  await f.n.cleanup(p); assert.equal(f.calls.filter(c => c.name === 'AdminDeleteUserCommand').length, 1);
});
