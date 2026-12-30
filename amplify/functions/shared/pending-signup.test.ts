import assert from 'node:assert/strict';
import test from 'node:test';
import { pendingSignup } from './pending-signup';

const id = '3f2b8c1e-9d4a-4b7e-8f21-6a5c0d9e1b23';
const cognito = (reply: () => any) => {
  const calls: any[] = [];
  return { calls, send: async (command: any) => { calls.push(command.input); return reply(); } } as any;
};

test('a saved sign-up still waiting for its code is pending', async () => {
  const c = cognito(() => ({ UserStatus: 'UNCONFIRMED' }));
  assert.deepEqual(await pendingSignup(id, c, 'pool-1'), { pending: true });
  assert.deepEqual(c.calls, [{ UserPoolId: 'pool-1', Username: id }]);
});

test('a deleted or never-created account is not pending, so the app starts again', async () => {
  const gone = cognito(() => { throw Object.assign(new Error('User does not exist.'), { name: 'UserNotFoundException' }); });
  assert.deepEqual(await pendingSignup(id, gone, 'pool-1'), { pending: false });
});

test('an account that is already confirmed is not pending', async () => {
  assert.deepEqual(await pendingSignup(id, cognito(() => ({ UserStatus: 'CONFIRMED' })), 'pool-1'), { pending: false });
});

test('only a random account name is looked up, never a phone number or email', async () => {
  const never = cognito(() => assert.fail('must not call Cognito'));
  for (const bad of ['+2348140779765', 'someone@example.com', '', null, 42, `${id} `, '3f2b8c1e-9d4a-1b7e-8f21-6a5c0d9e1b23']) {
    await assert.rejects(pendingSignup(bad, never, 'pool-1'), /INVALID_USERNAME/);
  }
});

test('other Cognito errors are passed on, so the app keeps the saved sign-up', async () => {
  const down = cognito(() => { throw Object.assign(new Error('Rate exceeded'), { name: 'TooManyRequestsException' }); });
  await assert.rejects(pendingSignup(id, down, 'pool-1'), /Rate exceeded/);
  await assert.rejects(pendingSignup(id, cognito(() => ({})), undefined), /NOT_READY/);
});
