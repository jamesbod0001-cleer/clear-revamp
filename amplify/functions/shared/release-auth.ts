import { CognitoIdentityProviderClient, InitiateAuthCommand, ListUsersCommand, RespondToAuthChallengeCommand } from '@aws-sdk/client-cognito-identity-provider';
import { fail } from './auth.utils';

/** The sentence for a password (or authenticator code) the sign-in service refused, so a caller can tell it apart. */
export const PASSWORD_NOT_ACCEPTED = 'Your password or verification code wasn’t accepted.';

/** Verify the caller's current password with Cognito; never return or log credentials/tokens. */
export async function requireReleaseAuthentication(sub: string, password: unknown, totp: unknown, cognito = new CognitoIdentityProviderClient({}), requireTotp = false) {
  if (typeof password !== 'string' || !password || password.length > 256) fail('REAUTH_REQUIRED', 'Confirm your password to release funds.');
  const users = await cognito.send(new ListUsersCommand({ UserPoolId: process.env.USER_POOL_ID!, Filter: `sub = "${sub}"`, Limit: 1 }));
  const username = users.Users?.[0]?.Username;
  if (!username) fail('REAUTH_FAILED', 'We couldn’t confirm your account.');
  try {
    let result: any = await cognito.send(new InitiateAuthCommand({ ClientId: process.env.USER_POOL_CLIENT_ID!, AuthFlow: 'USER_PASSWORD_AUTH', AuthParameters: { USERNAME: username, PASSWORD: password } }));
    if (result.ChallengeName === 'SOFTWARE_TOKEN_MFA') {
      if (typeof totp !== 'string' || !/^\d{6}$/.test(totp)) fail('MFA_REQUIRED', 'Enter the current code from your authenticator app.');
      result = await cognito.send(new RespondToAuthChallengeCommand({ ClientId: process.env.USER_POOL_CLIENT_ID!, ChallengeName: 'SOFTWARE_TOKEN_MFA', Session: result.Session,
        ChallengeResponses: { USERNAME: username, SOFTWARE_TOKEN_MFA_CODE: totp } }));
    } else if (requireTotp) fail('MFA_REQUIRED', 'This operation requires a fresh authenticator-app challenge.');
    if (!result.AuthenticationResult?.AccessToken) fail('REAUTH_FAILED', 'We can’t confirm it’s you with a password on this account. Set a Cleer PIN in Profile, then try again.');
  } catch (error: any) {
    if (['MFA_REQUIRED', 'REAUTH_FAILED'].includes(error.name)) throw error;
    // Say which it was: a wrong password, too many tries, or the check itself failing. Calling all three "wasn't
    // accepted" has people retyping a correct password until they are locked out.
    const kind = `${error?.name ?? ''} ${error?.message ?? ''}`;
    if (/attempts exceeded|TooManyRequests|LimitExceeded/i.test(kind)) fail('REAUTH_FAILED', 'Too many tries. Wait a few minutes, then try again.');
    if (/NotAuthorized|CodeMismatch|ExpiredCode|UserNotFound/i.test(kind)) fail('REAUTH_FAILED', PASSWORD_NOT_ACCEPTED);
    console.error('REAUTH_CHECK_FAILED', { name: error?.name });
    fail('REAUTH_FAILED', 'We couldn’t check your password just now. Nothing has changed. Try again in a few minutes.');
  }
}

/**
 * The same password check, asked before paying or changing a bank on a phone set to ask again that has no fingerprint
 * or face to ask. It proves who is holding the phone and does nothing else: no money moves and nothing is returned.
 */
export async function confirmIdentity(sub: string, input: { password?: unknown; totp?: unknown }, cognito?: CognitoIdentityProviderClient) {
  if (typeof input?.password !== 'string' || !input.password) fail('REAUTH_REQUIRED', 'Enter your password to continue.');
  await requireReleaseAuthentication(sub, input.password, input.totp, cognito);
  return { ok: true };
}
