import { defineAuth } from '@aws-amplify/backend';
import { cognitoCustomSms } from '../functions/cognito-custom-sms/resource';
import { cognitoPostConfirmation } from '../functions/cognito-post-confirmation/resource';
import { cognitoPreSignup } from '../functions/cognito-pre-signup/resource';

// Login codes only go through our sender once a real provider is set: on the mock they would never arrive.
const realMessaging = !!process.env.MESSAGING_PROVIDER && process.env.MESSAGING_PROVIDER !== 'mock';
// OTP_DELIVERY=aws uses our SNS sender for phone ownership verification.
const awsDelivery = process.env.OTP_DELIVERY === 'aws';

/**
 * v5: staff groups. Every staff member is in ADMIN plus exactly one role group.
 * Role → permission mapping lives in amplify/functions/shared/admin-permissions.ts (server is the source of truth).
 */
export const auth = defineAuth({
  loginWith: { phone: true, email: true },
  accountRecovery: 'EMAIL_AND_PHONE_WITHOUT_MFA',
  userAttributes: {
    phoneNumber: { required: true, mutable: true },
    email: { required: false, mutable: true },
    givenName: { required: true, mutable: true },
    familyName: { required: true, mutable: true },
    'custom:otp_channel': { dataType: 'String', mutable: true },
  },
  groups: ['ADMIN', 'SUPER_ADMIN', 'SUPERVISOR', 'SUPPORT_AGENT', 'RISK_ANALYST', 'FINANCE_OPS'],
  multifactor: { mode: 'OPTIONAL', totp: true, sms: true },
  ...(realMessaging || awsDelivery ? { senders: { sms: { handler: cognitoCustomSms } } } : {}),
  // Notes the time of a forgotten-password reset (shared/password-reset-guard.ts), and turns away a sign-up on a
  // number an account in use signs in with (shared/number-guard.ts).
  triggers: { postConfirmation: cognitoPostConfirmation, preSignUp: cognitoPreSignup },
});
