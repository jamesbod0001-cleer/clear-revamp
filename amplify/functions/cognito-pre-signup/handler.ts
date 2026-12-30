import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { refuseNumberMove, refuseRegisteredEmail } from '../shared/number-guard';

const cognito = new CognitoIdentityProviderClient({});

/**
 * A sign-up on a number another account uses is refused with "NUMBER_OWN_ACCOUNT: …" or "NUMBER_IN_USE: …", which
 * Cognito passes to the app inside its own error. A number held by an account unused for months is let through: its
 * new holder may start fresh (number-recovery.ts), which checks again when the code is confirmed.
 * A phone sign-up whose email already signs in to an account is refused with "EMAIL_ALREADY_REGISTERED: …": that
 * person has an account, perhaps opened by email with the phone never verified, which the number check can't see.
 */
export const handler = async (event: any) => {
  const attrs = event.request?.userAttributes ?? {};
  if (attrs.phone_number) {
    await refuseNumberMove(cognito, event.userPoolId, attrs.phone_number, { sub: null, email: attrs.email });
    // Only the app's own sign-up: staff invites and the email sign-up create accounts as admin, with their own checks.
    if (attrs.email && event.triggerSource === 'PreSignUp_SignUp') await refuseRegisteredEmail(cognito, event.userPoolId, attrs.email);
  }
  return event;
};
