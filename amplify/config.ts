// Deployment settings, read from the environment so each branch can differ.
const required = (name: string, sandboxDefault: string) => {
  const value = process.env[name];
  if (value) return value;
  if (process.env.AWS_BRANCH || process.env.BRANCH_NAME) throw new Error(`${name} must be set for hosted Amplify branches`);
  return sandboxDefault;
};

/** 'disabled' turns push off, so an environment shares no notification project with any other. */
export const pinpointAppId = () => required('PINPOINT_APP_ID', 'disabled');
export const pushEnabled = () => pinpointAppId() !== 'disabled';

/**
 * Notification emails come from NOTIFICATION_FROM_EMAIL, else a sender this deployment already sends from: the sign-up
 * codes' (OTP_EMAIL_FROM, or Cognito's CLEER_AUTH_FROM_EMAIL once it sends through SES), else the statements'. Empty: email off.
 */
export const notificationFromEmail = (source: Record<string, string | undefined> = process.env) =>
  source.NOTIFICATION_FROM_EMAIL || source.OTP_EMAIL_FROM
  || (source.CLEER_AUTH_EMAIL_MODE === 'DEVELOPER' && source.CLEER_AUTH_EMAIL_SOURCE_ARN ? source.CLEER_AUTH_FROM_EMAIL : '')
  || source.STATEMENT_FROM_EMAIL || '';

/** The SMS provider for notifications: MESSAGING_PROVIDER, else Termii when its SMS is on (as for sign-up codes), else the mock. */
export const messagingProvider = (source: Record<string, string | undefined> = process.env) =>
  source.MESSAGING_PROVIDER || (source.TERMII_SMS_ENABLED === 'true' ? 'termii' : 'mock');

/** The settings the 'termii' provider needs (shared/termii-sms.ts), added only when it is the provider. */
export const termiiSmsEnv = (secretRef: (name: string) => any): Record<string, any> => messagingProvider() !== 'termii' ? {} : {
  TERMII_SMS_ENABLED: 'true',
  TERMII_SMS_BASE_URL: process.env.TERMII_SMS_BASE_URL ?? '',
  ...(process.env.TERMII_SMS_SENDER_ID && process.env.TERMII_SMS_SENDER_ID !== 'Cleer' ? { TERMII_SMS_SENDER_ID: process.env.TERMII_SMS_SENDER_ID } : {}),
  TERMII_API_KEY: secretRef('TERMII_API_KEY'),
};

/**
 * SMS settings for a function that texts people. With Termii as the provider: only Termii's, because the generic
 * provider's key and inbound secret are then unread, and dropping them keeps functions near Lambda's 4 KB settings cap
 * under it. Otherwise the generic provider's settings, as given.
 */
export const smsEnv = (secretRef: (name: string) => any, generic: () => Record<string, any>): Record<string, any> =>
  messagingProvider() === 'termii' ? { MESSAGING_PROVIDER: 'termii', ...termiiSmsEnv(secretRef) } : generic();
