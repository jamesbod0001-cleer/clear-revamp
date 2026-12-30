import test from 'node:test';
import assert from 'node:assert/strict';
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
