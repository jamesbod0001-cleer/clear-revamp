import assert from 'node:assert/strict';
import test from 'node:test';
import { waSignup } from './wa-signup';

const PHONE = '+2348021234567';
function fakeCognito() {
  const users = new Map<string, any>(); const calls: string[] = [];
  return { users, calls, async send(c: any) {
    const name = c.constructor.name; const i = c.input; calls.push(name);
    if (name === 'AdminCreateUserCommand') { users.set(i.Username, Object.fromEntries(i.UserAttributes.map((a: any) => [a.Name, a.Value])).valueOf()); users.get(i.Username).sub = 'sub-1'; return {}; }
    if (name === 'AdminGetUserCommand') { const u = users.get(i.Username); if (!u) { const e = new Error('nf'); e.name = 'UserNotFoundException'; throw e; } return { UserAttributes: Object.entries(u).map(([Name, Value]) => ({ Name, Value })) }; }
    if (name === 'AdminSetUserPasswordCommand') return {};
    if (name === 'InitiateAuthCommand') return { AuthenticationResult: { AccessToken: 'access', IdToken: 'idtoken' } };
    if (name === 'GetUserAttributeVerificationCodeCommand') return {};
    if (name === 'VerifyUserAttributeCommand') { if (i.Code !== '123456') { const e = new Error('x'); e.name = 'CodeMismatchException'; throw e; } for (const u of users.values()) u.phone_number_verified = 'true'; return {}; }
    if (name === 'AdminDeleteUserCommand') { users.delete(i.Username); return {}; }
    throw new Error(`unexpected ${name}`);
  } };
}
const config = () => ({ pool: 'eu-west-1_pool', client: 'client', identityPool: 'eu-west-1:pool', region: 'eu-west-1' });

test('chat sign-up never marks the number verified itself; the code does, then the app’s syncProfile makes the profile', async () => {
  const cognito = fakeCognito(); const synced: any[] = []; const fetched: any[] = [];
  const s = waSignup(cognito, config, async p => { synced.push(p); return { id: 'sub-1' }; },
    (async (url: string, init: any) => { fetched.push([url, JSON.parse(init.body)]); return { ok: true, json: async () => ({ IdentityId: 'eu-west-1:abc' }) }; }) as any);
  const username = await s.start({ phone: PHONE, firstName: 'Ada', lastName: 'Obi' });
  assert.match(username, /^wa-[a-f0-9-]{36}$/);
  const u = cognito.users.get(username);
  assert.equal(u.phone_number_verified, 'false'); assert.equal(u.email, undefined); assert.equal(u['custom:otp_channel'], 'SMS');
  assert.ok(cognito.calls.includes('GetUserAttributeVerificationCodeCommand'), 'Cognito texts the code');
  await assert.rejects(s.finish(username, PHONE, '000000'), /SIGNUP_CODE_WRONG/);
  assert.equal(synced.length, 0);
  await assert.rejects(s.finish(username, '+2348000000000', '123456'), /SIGNUP_SESSION_EXPIRED/, 'only the number that started it');
  assert.equal(await s.finish(username, PHONE, '123456'), 'sub-1');
  assert.deepEqual(fetched[0][1], { IdentityPoolId: 'eu-west-1:pool', Logins: { 'cognito-idp.eu-west-1.amazonaws.com/eu-west-1_pool': 'idtoken' } });
  assert.equal(synced[0].arguments.action, 'syncProfile');
  assert.deepEqual(JSON.parse(synced[0].arguments.input), { identityId: 'eu-west-1:abc' });
  assert.equal(synced[0].request.headers.authorization, 'access');
  await s.discard(username, PHONE);
  assert.ok(cognito.users.has(username), 'a confirmed account is never discarded');
});

test('discard removes only an unconfirmed account this flow made', async () => {
  const cognito = fakeCognito();
  const s = waSignup(cognito, config, async () => ({ id: 'sub-1' }));
  const username = await s.start({ phone: PHONE, firstName: 'Ada', lastName: 'Obi', email: 'ada@example.com' });
  assert.equal(cognito.users.get(username).email_verified, 'false');
  await s.discard('someone-else', PHONE);
  await s.discard(username, '+2348000000000');
  assert.ok(cognito.users.has(username));
  await s.discard(username, PHONE);
  assert.ok(!cognito.users.has(username));
});
