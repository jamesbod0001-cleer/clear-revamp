import { recordPasswordReset } from '../shared/password-reset-guard';

/**
 * Cognito PostConfirmation. Only a forgotten-password reset is acted on: its time is noted so money the person
 * releases soon afterwards waits before it is sent (shared/password-reset-guard.ts).
 *
 * It must never fail. By the time this runs the sign-up or the new password is already saved, and an error here
 * would only show the person a failure for something that worked.
 */
export const handler = async (event: any) => {
  if (event?.triggerSource === 'PostConfirmation_ConfirmForgotPassword') {
    try {
      const saved = await recordPasswordReset(String(event.request?.userAttributes?.sub ?? ''));
      if (!saved) console.warn('Password reset not noted: no table or no account id');
    } catch (e: any) {
      console.error('Password reset not noted', { reason: String(e?.name ?? e).slice(0, 60) });
    }
  }
  return event;
};
