import { deploymentPublicWebBase } from '../shared/public-web-base';
import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv, idRequiredFromDayOne } from '../shared/business-env';
import { pinpointAppId } from '../../config';

export const growthAction = defineFunction({
  name: 'growth-action',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 30,
  resourceGroupName: 'data',
  environment: {
    ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
    FLW_PAYMENTS_READY: process.env.FLW_PAYMENTS_READY ?? 'false',
    // Checks the courier price a buyer chose, so it goes on the deal in the same write that creates it.
    HANDOVER_CODE_KEY: secret('HANDOVER_CODE_KEY'),
    PINPOINT_APP_ID: pinpointAppId(),
    NOTIFICATION_FROM_EMAIL: process.env.NOTIFICATION_FROM_EMAIL || '',
    MESSAGING_PROVIDER: process.env.MESSAGING_PROVIDER || 'mock',
    MESSAGING_USERNAME: process.env.MESSAGING_USERNAME || '',
    MESSAGING_SENDER_ID: process.env.MESSAGING_SENDER_ID || 'Cleer',
    MESSAGING_SMS_URL: process.env.MESSAGING_SMS_URL || '',
    MESSAGING_API_KEY: secret('MESSAGING_API_KEY'),
    FLW_PROD_CLIENT_ID: secret('FLW_PROD_CLIENT_ID'),
    FLW_PROD_CLIENT_SECRET: secret('FLW_PROD_CLIENT_SECRET'),
    FLW_SANDBOX_CLIENT_ID: secret('FLW_SANDBOX_CLIENT_ID'),
    FLW_SANDBOX_CLIENT_SECRET: secret('FLW_SANDBOX_CLIENT_SECRET'),
    PUBLIC_WEB_BASE: deploymentPublicWebBase(),
    BANK_CHECK_ACCOUNT_NUMBER: process.env.BANK_CHECK_ACCOUNT_NUMBER || '',
    BANK_CHECK_BANK_NAME: process.env.BANK_CHECK_BANK_NAME || '',
    BANK_CHECK_ACCOUNT_NAME: process.env.BANK_CHECK_ACCOUNT_NAME || 'Cleer Verify',
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
    // Cleer's WhatsApp number (digits only) for the app's "Open WhatsApp" button; empty hides the button.
    WHATSAPP_CHAT_NUMBER: process.env.WHATSAPP_CHAT_NUMBER ?? '',
    // Ava's voice (ava-voice.ts): Azure Speech. Set the secret to "none" to keep the phone's voice.
    AZURE_SPEECH_KEY: secret('AZURE_SPEECH_KEY'),
    // Set only when given: this function sits at Lambda's 4 KB settings limit, and an empty name still takes room.
    ...(process.env.AZURE_SPEECH_REGION ? { AZURE_SPEECH_REGION: process.env.AZURE_SPEECH_REGION } : {}),
    ...(process.env.AVA_VOICE_NAME ? { AVA_VOICE_NAME: process.env.AVA_VOICE_NAME } : {}),
  },
});
