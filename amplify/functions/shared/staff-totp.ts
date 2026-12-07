import { AdminGetUserCommand, ListUsersCommand, type CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { fail } from './auth.utils';

const checked = new Map<string, number>();

/**
 * Staff must have an authenticator app enrolled before any staff tool answers, reads included.
 * A person holding only the emailed temporary password must not be able to read customer data.
 * Checked at most every 5 minutes per person.
 */
export async function requireStaffTotp(cognito: Pick<CognitoIdentityProviderClient, 'send'>, userPoolId: string | undefined, sub: string, now = Date.now()) {
  if (!userPoolId) {
    // A deployed function with no pool configured refuses everyone. Only offline tests run without one.
    if (process.env.AWS_LAMBDA_FUNCTION_NAME) fail('FORBIDDEN', 'Staff sign-in checks are unavailable.');
    return;
  }
  if ((checked.get(sub) ?? 0) > now) return;
  if (!/^[a-zA-Z0-9:_-]{1,128}$/.test(sub)) fail('FORBIDDEN');
  const found: any = await cognito.send(new ListUsersCommand({ UserPoolId: userPoolId, Filter: `sub = "${sub}"`, Limit: 1 }));
  const username = found.Users?.[0]?.Username;
  if (!username) fail('FORBIDDEN');
  const user: any = await cognito.send(new AdminGetUserCommand({ UserPoolId: userPoolId, Username: username }));
  if (!user.UserMFASettingList?.includes('SOFTWARE_TOKEN_MFA')) fail('MFA_REQUIRED', 'Set up an authenticator app before using staff tools.');
  checked.set(sub, now + 300_000);
}
