import { AdminDeleteUserCommand, CognitoIdentityProviderClient, ListUsersCommand } from '@aws-sdk/client-cognito-identity-provider';
import { refuseNumberMove, refuseRegisteredEmail } from '../shared/number-guard';
import { refuseNonMobile } from '../shared/phone-line-check';

const cognito = new CognitoIdentityProviderClient({});

/**
 * An app sign-up on a number that isn't a SIM-card mobile is refused with "NUMBER_INVALID: …" or "NUMBER_NOT_MOBILE: …"
 * before any account exists or any code is paid for (shared/phone-line-check.ts).
 * A sign-up on a number another account uses is refused with "NUMBER_OWN_ACCOUNT: …" or "NUMBER_IN_USE: …", which
 * Cognito passes to the app inside its own error. A number held by an account unused for months is let through: its
 * new holder may start fresh (number-recovery.ts), which checks again when the code is confirmed.
 * A phone sign-up whose email already signs in to an account is refused with "EMAIL_ALREADY_REGISTERED: …": that
 * person has an account, perhaps opened by email with the phone never verified, which the number check can't see.
 * A sign-up that goes ahead replaces any earlier one on the same number that never proved it, so a number has at
 * most one sign-up waiting for its code.
 */
export const handler = async (event: any) => {
  const attrs = event.request?.userAttributes ?? {};
  if (attrs.phone_number) {
    // Only the app's own sign-up: staff invites and the email sign-up create accounts as admin, with their own checks
    // (their codes still go through the same number check in cognito-custom-sms).
    const appSignUp = event.triggerSource === 'PreSignUp_SignUp';
    if (appSignUp) refuseNonMobile(attrs.phone_number);
    await refuseNumberMove(cognito, event.userPoolId, attrs.phone_number, { sub: null, email: attrs.email });
    if (attrs.email && appSignUp) await refuseRegisteredEmail(cognito, event.userPoolId, attrs.email);
    if (appSignUp) await dropWaitingSignUps(event.userPoolId, attrs.phone_number);
  }
  return event;
};

/** Most waiting sign-ups removed per request; any more on one number are left for the next sign-up. */
const MAX_DROPPED = 5;

/**
 * Removes earlier sign-ups on `phone` that never proved it (UNCONFIRMED, number not verified). Sign-ups use a hidden
 * username with the number as an alias, so without this each attempt left another never-used account on the number.
 * Nothing is lost: such an account never signed in. A confirmed account is never touched. A failure here is logged
 * and the sign-up still goes ahead.
 */
async function dropWaitingSignUps(poolId: string, phone: string) {
  if (!/^\+[1-9]\d{6,14}$/.test(phone)) return;
  try {
    const found = await cognito.send(new ListUsersCommand({ UserPoolId: poolId, Filter: `phone_number = "${phone}"`, Limit: 20 }));
    const waiting = (found?.Users ?? []).filter((u: any) => u.UserStatus === 'UNCONFIRMED' && u.Username &&
      !(u.Attributes ?? []).some((a: any) => a.Name === 'phone_number_verified' && a.Value === 'true')).slice(0, MAX_DROPPED);
    for (const u of waiting) await cognito.send(new AdminDeleteUserCommand({ UserPoolId: poolId, Username: u.Username }));
    if (waiting.length) console.info('WAITING_SIGNUPS_REPLACED', { count: waiting.length, number: `•••${phone.slice(-4)}` });
  } catch (e: any) {
    console.warn('WAITING_SIGNUPS_NOT_CLEARED', { error: e?.name ?? 'Error' });
  }
}
