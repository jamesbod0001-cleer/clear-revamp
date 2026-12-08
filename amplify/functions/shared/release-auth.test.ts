import test from 'node:test';
import assert from 'node:assert/strict';
import { confirmIdentity, requireReleaseAuthentication } from './release-auth';

test('release authentication uses the caller identity, checks MFA, and never returns tokens', async () => {
  const seen: any[] = [];
  const client = { send: async (command: any) => {
    seen.push(command.input);
    if (command.constructor.name === 'ListUsersCommand') return { Users: [{ Username: 'caller-uuid' }] };
    if (command.constructor.name === 'InitiateAuthCommand') return { ChallengeName: 'SOFTWARE_TOKEN_MFA', Session: 'challenge' };
    return { AuthenticationResult: { AccessToken: 'never-return' } };
  } } as any;
  assert.equal(await requireReleaseAuthentication('caller-sub', 'password', '123456', client), undefined);
  assert.equal(seen[0].Filter, 'sub = "caller-sub"');
  assert.equal(seen[1].AuthParameters.USERNAME, 'caller-uuid');
  assert.equal(seen[2].ChallengeResponses.SOFTWARE_TOKEN_MFA_CODE, '123456');
});
test('release authentication rejects absent credentials, missing MFA and provider failures', async () => {
  await assert.rejects(requireReleaseAuthentication('caller', '', null, {} as any), /REAUTH_REQUIRED/);
  const client = { send: async (c: any) => c.constructor.name === 'ListUsersCommand' ? { Users: [{ Username: 'caller' }] } : { ChallengeName: 'SOFTWARE_TOKEN_MFA', Session: 'challenge' } } as any;
  await assert.rejects(requireReleaseAuthentication('caller', 'password', undefined, client), /MFA_REQUIRED/);
  const failing = { send: async (c: any) => { if (c.constructor.name === 'ListUsersCommand') return { Users: [{ Username: 'caller' }] }; throw new Error('sensitive provider detail'); } } as any;
  await assert.rejects(requireReleaseAuthentication('caller', 'wrong', undefined, failing), error => /REAUTH_FAILED/.test(String(error)) && !/sensitive provider detail/.test(String(error)));
});

test('the second check on a shared phone accepts only the caller’s own password and hands nothing back', async () => {
  const seen: any[] = [];
  const cognito = (password: string) => ({ send: async (command: any) => {
    seen.push(command.input);
    if (command.constructor.name === 'ListUsersCommand') return { Users: [{ Username: 'caller-uuid' }] };
    if (command.input.AuthParameters.PASSWORD !== password) throw new Error('NotAuthorizedException');
    return { AuthenticationResult: { AccessToken: 'never-return' } };
  } }) as any;
  assert.deepEqual(await confirmIdentity('caller-sub', { password: 'Correct-horse-9' }, cognito('Correct-horse-9')), { ok: true });
  assert.equal(seen[0].Filter, 'sub = "caller-sub"');
  assert.equal(seen[1].AuthParameters.USERNAME, 'caller-uuid');
  await assert.rejects(confirmIdentity('caller-sub', { password: 'guess' }, cognito('Correct-horse-9')), /REAUTH_FAILED\|Your password or verification code wasn’t accepted\./);
  // Nothing typed never reaches Cognito, and says what to do in its own words rather than the release wording.
  const before = seen.length;
  await assert.rejects(confirmIdentity('caller-sub', {}, cognito('x')), /REAUTH_REQUIRED\|Enter your password to continue\./);
  await assert.rejects(confirmIdentity('caller-sub', { password: 12345 as any }, cognito('x')), /REAUTH_REQUIRED/);
  assert.equal(seen.length, before);
});
