import { defineAuth } from '@aws-amplify/backend';
import { cognitoCustomSms } from '../functions/cognito-custom-sms/resource';
import { cognitoPostConfirmation } from '../functions/cognito-post-confirmation/resource';
import { cognitoPreSignup } from '../functions/cognito-pre-signup/resource';


/**
 * v5: staff groups. Every staff member is in ADMIN plus exactly one role group.
 * Role → permission mapping lives in amplify/functions/shared/admin-permissions.ts (server is the source of truth).
 */
export const auth = defineAuth({
  loginWith: { phone: true, email: true },
  // Forgotten passwords are reset by a text to the verified phone; email only for an account with no verified phone
  // (email sign-ups), so an email a stolen sign-in swapped in can't reset the password (shared/contact-change.ts).
  accountRecovery: 'PHONE_WITHOUT_MFA_AND_EMAIL',
  userAttributes: {
    phoneNumber: { required: true, mutable: true },
    email: { required: false, mutable: true },
    givenName: { required: true, mutable: true },
    familyName: { required: true, mutable: true },
    'custom:otp_channel': { dataType: 'String', mutable: true },
  },
  groups: ['ADMIN', 'SUPER_ADMIN', 'SUPERVISOR', 'SUPPORT_AGENT', 'RISK_ANALYST', 'FINANCE_OPS'],
  multifactor: { mode: 'OPTIONAL', totp: true, sms: true },
  // Every code goes through Cleer's sender, so none that proves a number skips the number check (shared/number-guard.ts).
  // Without a real messaging provider it sends through AWS SNS (cognito-custom-sms/resource.ts otpDelivery).
  senders: { sms: { handler: cognitoCustomSms } },
  // Notes the time of a forgotten-password reset (shared/password-reset-guard.ts), and turns away a sign-up on a
  // number an account in use signs in with (shared/number-guard.ts).
  // customMessage: the SMS sender also hears of an email change the moment it is asked for, and tells the old number
  // and old email (shared/contact-change.ts). It leaves Cognito's message as it is.
  triggers: { postConfirmation: cognitoPostConfirmation, preSignUp: cognitoPreSignup, customMessage: cognitoCustomSms },
});
