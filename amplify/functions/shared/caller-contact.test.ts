import { test } from 'node:test';
import assert from 'node:assert/strict';
import { callerContact } from './caller-contact';
test('access-token calls load actual contact proof from Cognito instead of trusting missing token fields', async () => {
  let token;
  const result = await callerContact({ identity: { claims: { sub: 'user', username: 'email-user' } }, request: { headers: { Authorization: 'Bearer access' } } }, 'user', { send: async (c: any) => { token = c.input.AccessToken; return { UserAttributes: [{ Name: 'sub', Value: 'user' }, { Name: 'email_verified', Value: 'true' }, { Name: 'phone_number_verified', Value: 'false' }] }; } });
  assert.equal(token, 'access'); assert.equal(result.phone_number_verified, 'false'); assert.equal(result.email_verified, 'true');
});
test('caller contact rejects a different subject and accepts only already-validated ID-token proof as fallback', async () => {
  await assert.rejects(callerContact({ identity: { claims: { sub: 'user' } }, request: { headers: { authorization: 'access' } } }, 'user', { send: async () => ({ UserAttributes: [{ Name: 'sub', Value: 'other' }] }) }), /CONTACT_IDENTITY_MISMATCH/);
  const claims = { sub: 'user', email_verified: true };
  assert.deepEqual(await callerContact({ identity: { claims } }, 'user'), claims);
  await assert.rejects(callerContact({ identity: { claims: { sub: 'user', email_verified: false } } }, 'user'), /CONTACT_IDENTITY_UNAVAILABLE/);
});
