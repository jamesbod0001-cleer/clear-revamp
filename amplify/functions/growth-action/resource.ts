import { deploymentPublicWebBase } from '../shared/public-web-base';
import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv, idRequiredFromDayOne } from '../shared/business-env';
import { pinpointAppId, notificationFromEmail, messagingProvider, termiiSmsEnv } from '../../config';

// This function sits at Lambda's 4 KB settings limit: a setting with nothing in it still takes room, so those are left out.
const only = (name: string, value: string | undefined): Record<string, string> => (value ? { [name]: value } : {});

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
    ...only('NOTIFICATION_FROM_EMAIL', notificationFromEmail()),
    MESSAGING_PROVIDER: messagingProvider(),
    ...termiiSmsEnv(secret),
    ...only('MESSAGING_USERNAME', process.env.MESSAGING_USERNAME),
    MESSAGING_SENDER_ID: process.env.MESSAGING_SENDER_ID || 'Cleer',
    ...only('MESSAGING_SMS_URL', process.env.MESSAGING_SMS_URL),
    MESSAGING_API_KEY: secret('MESSAGING_API_KEY'),
    // Only the pair for this environment's mode (the handler picks by AMPLIFY_DATA_BUSINESS_ENV), as whatsapp-assistant
    // does: carrying both pushed this function past Lambda's 4 KB settings cap on the testing deploy of 21 Dec 2026.
    ...(resolveBusinessEnv() === 'prod'
      ? { FLW_PROD_CLIENT_ID: secret('FLW_PROD_CLIENT_ID'), FLW_PROD_CLIENT_SECRET: secret('FLW_PROD_CLIENT_SECRET') }
      : { FLW_SANDBOX_CLIENT_ID: secret('FLW_SANDBOX_CLIENT_ID'), FLW_SANDBOX_CLIENT_SECRET: secret('FLW_SANDBOX_CLIENT_SECRET') }),
    PUBLIC_WEB_BASE: deploymentPublicWebBase(),
    // v6-actions.ts reads these as empty when they are not set, and names the account 'Cleer Verify' by default.
    ...only('BANK_CHECK_ACCOUNT_NUMBER', process.env.BANK_CHECK_ACCOUNT_NUMBER),
    ...only('BANK_CHECK_BANK_NAME', process.env.BANK_CHECK_BANK_NAME),
    ...only('BANK_CHECK_ACCOUNT_NAME', process.env.BANK_CHECK_ACCOUNT_NAME === 'Cleer Verify' ? undefined : process.env.BANK_CHECK_ACCOUNT_NAME),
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
