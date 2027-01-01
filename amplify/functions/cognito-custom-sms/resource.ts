import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv } from '../shared/business-env';

/**
 * How codes are sent. Cleer's sender is attached on every deployment, so every code that proves a phone number passes
 * the number check (shared/number-guard.ts), whoever would deliver it. With a real messaging provider codes go
 * through it unless OTP_DELIVERY says 'aws'; with none (the mock), through AWS SNS, which is what Cognito itself
 * would have used.
 */
export function otpDelivery(source: NodeJS.ProcessEnv = process.env): 'aws' | '' {
  if (source.OTP_DELIVERY === 'aws') return 'aws';
  const realMessaging = !!source.MESSAGING_PROVIDER && source.MESSAGING_PROVIDER !== 'mock';
  return realMessaging ? '' : 'aws';
}

/**
 * Attached in auth/resource.ts as the SMS sender on every deployment (+ senderKmsKey in backend.ts)
 * and add the user attribute  'custom:otp_channel': { dataType: 'String', mutable: true }.
 * Abroad sign-up uses loginWith { phone: true, email: true } and email as a required attribute.
 */
export const cognitoCustomSms = defineFunction({
  name: 'cognito-custom-sms',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 15,
  resourceGroupName: 'auth',
  environment: {
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
    OTP_DELIVERY: otpDelivery(),
    WHATSAPP_OTP_ENABLED: process.env.WHATSAPP_OTP_ENABLED ?? 'false',
    NANP_SMS_READY: process.env.NANP_SMS_READY ?? 'false',
    // Daily ceilings on codes sent (all numbers, and numbers outside Nigeria). OTP_LIMIT_TABLE is added in backend.ts.
    OTP_DAILY_CAP: process.env.OTP_DAILY_CAP || '2000',
    OTP_ABROAD_DAILY_CAP: process.env.OTP_ABROAD_DAILY_CAP || '200',
    OTP_EMAIL_FROM: process.env.OTP_EMAIL_FROM || '',
    MESSAGING_PROVIDER: process.env.MESSAGING_PROVIDER || 'mock',
    MESSAGING_USERNAME: process.env.MESSAGING_USERNAME || '',
    MESSAGING_SENDER_ID: process.env.MESSAGING_SENDER_ID || 'Cleer',
    MESSAGING_API_KEY: secret('MESSAGING_API_KEY'),
    WHATSAPP_OTP_URL: process.env.WHATSAPP_OTP_URL || '',
    TERMII_SMS_ENABLED: process.env.TERMII_SMS_ENABLED ?? 'false',
    TERMII_SMS_BASE_URL: process.env.TERMII_SMS_BASE_URL ?? '',
    TERMII_SMS_SENDER_ID: process.env.TERMII_SMS_SENDER_ID ?? 'Cleer',
    // Only deployments that turn Termii SMS, the voice call or the line check on need the key.
    TERMII_API_KEY: process.env.TERMII_SMS_ENABLED === 'true' || process.env.VOICE_OTP_ENABLED === 'true' || process.env.TERMII_LOOKUP_ENABLED === 'true' ? secret('TERMII_API_KEY') : '',
    // Termii's live check that a number getting a code is a SIM-card mobile (shared/phone-line-check.ts). Off until
    // Termii has switched its Status service on for the account and one real answer for a virtual number has been seen.
    TERMII_LOOKUP_ENABLED: process.env.TERMII_LOOKUP_ENABLED ?? 'false',
    // "Call me and read it out": the code spoken on a call through Termii (shared/termii-voice.ts). Uses
    // TERMII_SMS_BASE_URL and TERMII_API_KEY. Off until a deployment has tried a call on its own Termii account.
    VOICE_OTP_ENABLED: process.env.VOICE_OTP_ENABLED ?? 'false',
    WHATSAPP_PROVIDER: process.env.WHATSAPP_PROVIDER ?? 'meta',
    WHATSAPP_TERMII_BASE_URL: process.env.WHATSAPP_TERMII_BASE_URL ?? '',
    WHATSAPP_OTP_LANGUAGE: process.env.WHATSAPP_OTP_LANGUAGE || 'en',
    WHATSAPP_OTP_TEMPLATE: process.env.WHATSAPP_OTP_TEMPLATE || 'cleer_otp',
    WHATSAPP_PHONE_NUMBER_ID: process.env.WHATSAPP_PHONE_NUMBER_ID ?? '',
    WHATSAPP_API_KEY: secret('WHATSAPP_API_KEY'),
    // KMS_KEY_ARN is added in backend.ts from the sender key
  },
});
