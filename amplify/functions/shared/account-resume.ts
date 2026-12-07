import { fail } from './auth.utils';

/**
 * Ends the user's own pause. A staff freeze or a closed account stays as it is. The app asks on every sign-in
 * ("Log in any time to resume"); for an account that isn't paused that is a no-op rather than an error.
 */
export async function resumeAccount(client: any, sub: string, onSignIn: boolean) {
  const { data: me } = await client.models.User.get({ id: sub });
  if (me?.accountStatus !== 'PAUSED') {
    if (onSignIn) return { ok: true, resumed: false };
    fail('NOT_PAUSED', 'Your account isn’t paused. Contact support if you need help.');
  }
  await client.models.User.update({ id: sub, accountStatus: 'ACTIVE' });
  return { ok: true, resumed: true, message: 'Welcome back. Your account is active again.' };
}
