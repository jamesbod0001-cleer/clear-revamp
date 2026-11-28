import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv } from '../shared/business-env';

/**
 * Attach in auth/resource.ts:  triggers: { customSmsSender: cognitoCustomSms }  (+ senderKmsKey in backend.ts)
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
    OTP_DELIVERY: process.env.OTP_DELIVERY || '',
    WHATSAPP_OTP_ENABLED: process.env.WHATSAPP_OTP_ENABLED ?? 'false',
    NANP_SMS_READY: process.env.NANP_SMS_READY ?? 'false',
    OTP_EMAIL_FROM: process.env.OTP_EMAIL_FROM || '',
    MESSAGING_PROVIDER: process.env.MESSAGING_PROVIDER || 'mock',
    MESSAGING_USERNAME: process.env.MESSAGING_USERNAME || '',
    MESSAGING_SENDER_ID: process.env.MESSAGING_SENDER_ID || 'Cleer',
    MESSAGING_API_KEY: secret('MESSAGING_API_KEY'),
    WHATSAPP_OTP_URL: process.env.WHATSAPP_OTP_URL || '',
    WHATSAPP_OTP_LANGUAGE: process.env.WHATSAPP_OTP_LANGUAGE || 'en',
    WHATSAPP_OTP_TEMPLATE: process.env.WHATSAPP_OTP_TEMPLATE || 'cleer_otp',
    WHATSAPP_API_KEY: secret('WHATSAPP_API_KEY'),
    // KMS_KEY_ARN is added in backend.ts from the sender key
  },
});
