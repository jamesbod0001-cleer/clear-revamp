import { defineAuth } from '@aws-amplify/backend';
import { cognitoCustomSms } from '../functions/cognito-custom-sms/resource';

// Login codes only go through our sender once a real provider is set: on the mock they would never arrive.
const realMessaging = !!process.env.MESSAGING_PROVIDER && process.env.MESSAGING_PROVIDER !== 'mock';
// OTP_DELIVERY=aws sends codes with our sender using only AWS: SNS for SMS, SES for email.
const awsDelivery = process.env.OTP_DELIVERY === 'aws';

/**
 * v5: staff groups. Every staff member is in ADMIN plus exactly one role group.
 * Role → permission mapping lives in amplify/functions/shared/admin-permissions.ts (server is the source of truth).
 */
export const auth = defineAuth({
  loginWith: { phone: true, email: true },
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
});
