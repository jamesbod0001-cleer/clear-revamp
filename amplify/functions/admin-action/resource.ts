import { defineFunction, secret } from '@aws-amplify/backend';
import { messagingProvider, termiiSmsEnv } from '../../config';
import { resolveBusinessEnv, idRequiredFromDayOne } from '../shared/business-env';

export const adminAction = defineFunction({
  name: 'admin-action',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 30,
  resourceGroupName: 'data',
  environment: {
    ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
    WHATSAPP_SUPPORT_ENABLED: process.env.WHATSAPP_SUPPORT_ENABLED ?? 'false',
    WHATSAPP_BUSINESS_ACCOUNT_ID: process.env.WHATSAPP_BUSINESS_ACCOUNT_ID ?? '',
    WHATSAPP_PHONE_NUMBER_ID: process.env.WHATSAPP_PHONE_NUMBER_ID ?? '',
    WHATSAPP_OTP_URL: process.env.WHATSAPP_OTP_URL ?? '',
    WHATSAPP_PROVIDER: process.env.WHATSAPP_PROVIDER ?? 'meta',
    WHATSAPP_TERMII_BASE_URL: process.env.WHATSAPP_TERMII_BASE_URL ?? '',
    WHATSAPP_API_KEY: process.env.WHATSAPP_SUPPORT_ENABLED === 'true' ? secret('WHATSAPP_API_KEY') : '',
    // Termii texts when it is the provider; the generic settings stay for inbound replies and voice.
    MESSAGING_PROVIDER: messagingProvider(),
    ...termiiSmsEnv(secret),
    MESSAGING_SMS_URL: process.env.MESSAGING_SMS_URL || '',
    MESSAGING_VOICE_URL: process.env.MESSAGING_VOICE_URL || '',
    MESSAGING_API_KEY: secret('MESSAGING_API_KEY'),
    MESSAGING_USERNAME: process.env.MESSAGING_USERNAME || '',
    MESSAGING_VOICE_NUMBER: process.env.MESSAGING_VOICE_NUMBER || '',
    USSD_CODE: process.env.USSD_CODE || '',
    MESSAGING_SENDER_ID: process.env.MESSAGING_SENDER_ID || 'Cleer',
    MESSAGING_INBOUND_SECRET: secret('MESSAGING_INBOUND_SECRET'),
  },
});
