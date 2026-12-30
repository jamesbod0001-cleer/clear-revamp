import { AdminGetUserCommand, type CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';

/**
 * Whether a sign-up the phone saved is still waiting for its code.
 *
 * The app keeps the hidden account name of a sign-up it started, so a lost reply can't open a second account, and asks
 * Cognito to resend that account's code next time. Cognito hides whether an account exists, so for an account that
 * has since gone (deleted, or never created) it answers "code sent" to a made-up number and sends nothing; the app
 * would wait for that code for ever. The app asks here first and starts again when the answer is no.
 *
 * Only the random account name (a v4 UUID the phone made) is accepted, never a phone number or email, so this can't be
 * used to learn whether someone has a Cleer account.
 */
const UUID_V4 = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export async function pendingSignup(username: unknown, cognito: Pick<CognitoIdentityProviderClient, 'send'>, poolId: string | undefined) {
  if (typeof username !== 'string' || !UUID_V4.test(username)) throw Object.assign(new Error('INVALID_USERNAME'), { code: 'INVALID_USERNAME' });
  if (!poolId) throw Object.assign(new Error('NOT_READY'), { code: 'NOT_READY' });
  try {
    const user: any = await cognito.send(new AdminGetUserCommand({ UserPoolId: poolId, Username: username }));
    return { pending: user?.UserStatus === 'UNCONFIRMED' };
  } catch (e: any) {
    if (e?.name === 'UserNotFoundException') return { pending: false };
    throw e;
  }
}
