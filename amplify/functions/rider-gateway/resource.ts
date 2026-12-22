import { defineFunction, secret } from '@aws-amplify/backend';
import { messagingProvider, smsReplyEnv, termiiSmsEnv } from '../../config';
import { resolveBusinessEnv, identitySandbox, identityLiveOnTesting, idRequiredFromDayOne } from '../shared/business-env';

export const riderGateway = defineFunction({
  name: 'rider-gateway',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 45, // identity + bank checks
  resourceGroupName: 'data',
  environment: {
    ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
    HANDOVER_CODE_KEY: secret('HANDOVER_CODE_KEY'),
    // Termii texts when it is the provider; the generic settings stay for inbound replies and voice.
    MESSAGING_PROVIDER: messagingProvider(),
    ...termiiSmsEnv(secret),
    // Calls, USSD and SMS replies through Africa's Talking beside Termii's texts; the generic settings below are its own.
    ...(process.env.MESSAGING_VOICE_PROVIDER === 'africastalking' ? { MESSAGING_VOICE_PROVIDER: 'africastalking' } : {}),
    ...smsReplyEnv(),
    MESSAGING_SMS_URL: process.env.MESSAGING_SMS_URL || '',
    MESSAGING_VOICE_URL: process.env.MESSAGING_VOICE_URL || '',
    MESSAGING_API_KEY: secret('MESSAGING_API_KEY'),
    MESSAGING_USERNAME: process.env.MESSAGING_USERNAME || '',
    MESSAGING_VOICE_NUMBER: process.env.MESSAGING_VOICE_NUMBER || '',
    USSD_CODE: process.env.USSD_CODE || '',
    // Riders working in WhatsApp chat (shared/wa-bot/rider-chat.ts), via the assistant. Off unless set to true.
    WHATSAPP_RIDER_CHAT_ENABLED: process.env.WHATSAPP_RIDER_CHAT_ENABLED ?? 'false',
    MESSAGING_SENDER_ID: process.env.MESSAGING_SENDER_ID || 'Cleer',
    MESSAGING_INBOUND_SECRET: secret('MESSAGING_INBOUND_SECRET'),
    // Rider payee verification (identity + bank account name) on the rider link page.
    IDENTITY_PROVIDER: process.env.IDENTITY_PROVIDER || 'mock',
    IDENTITY_SANDBOX: identitySandbox(), ...(identityLiveOnTesting() ? { IDENTITY_LIVE_ON_TESTING: 'true' } : {}),
    IDENTITY_BASE_URL: process.env.IDENTITY_BASE_URL || '',
    DOJAH_BASE_URL: process.env.DOJAH_BASE_URL || '',
    DOJAH_APP_ID: process.env.DOJAH_APP_ID || '',
    ...(process.env.IDENTITY_PROVIDER === 'dojah' && process.env.DOJAH_SECRET_ID
      ? { DOJAH_SECRET_ID: process.env.DOJAH_SECRET_ID }
      : { IDENTITY_API_KEY: secret('IDENTITY_API_KEY'), IDENTITY_APP_ID: secret('IDENTITY_APP_ID') }),
    NIN_PEPPER: secret('NIN_PEPPER'),
    FLW_PROD_CLIENT_ID: secret('FLW_PROD_CLIENT_ID'),
    FLW_PROD_CLIENT_SECRET: secret('FLW_PROD_CLIENT_SECRET'),
    FLW_SANDBOX_CLIENT_ID: secret('FLW_SANDBOX_CLIENT_ID'),
    FLW_SANDBOX_CLIENT_SECRET: secret('FLW_SANDBOX_CLIENT_SECRET'),
  },
});
