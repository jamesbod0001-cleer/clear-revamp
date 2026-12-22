import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { refuseNumberMove } from '../shared/number-guard';

const cognito = new CognitoIdentityProviderClient({});

/**
 * A sign-up on a number another account uses is refused with "NUMBER_OWN_ACCOUNT: …" or "NUMBER_IN_USE: …", which
 * Cognito passes to the app inside its own error. A number held by an account unused for months is let through: its
 * new holder may start fresh (number-recovery.ts), which checks again when the code is confirmed.
 */
export const handler = async (event: any) => {
  const attrs = event.request?.userAttributes ?? {};
  if (attrs.phone_number) await refuseNumberMove(cognito, event.userPoolId, attrs.phone_number, { sub: null, email: attrs.email });
  return event;
};
