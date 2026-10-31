import { defineAuth } from '@aws-amplify/backend';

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
  },
  groups: ['ADMIN', 'SUPER_ADMIN', 'SUPERVISOR', 'SUPPORT_AGENT', 'RISK_ANALYST', 'FINANCE_OPS'],
  multifactor: { mode: 'OPTIONAL', totp: true, sms: true },
});
