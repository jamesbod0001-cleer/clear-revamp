import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv } from '../shared/business-env';

export const deliveryAction = defineFunction({
  name: 'delivery-action',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 25,
  resourceGroupName: 'data',
  environment: {
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
    HANDOVER_CODE_KEY: secret('HANDOVER_CODE_KEY'),
    SHIPBUBBLE_CONTACT_DOMAIN: process.env.SHIPBUBBLE_CONTACT_DOMAIN || 'cleerpayments.com',
    SHIPBUBBLE_BASE_URL: process.env.SHIPBUBBLE_BASE_URL || 'https://api.shipbubble.com',
    SHIPBUBBLE_API_KEY: secret('SHIPBUBBLE_API_KEY'),
    SHIPBUBBLE_CATEGORY_ID: process.env.SHIPBUBBLE_CATEGORY_ID || '0',
    SHIPBUBBLE_SERVICE_CODES: process.env.SHIPBUBBLE_SERVICE_CODES || '',
    CLEER_SUPPORT_PHONE: process.env.CLEER_SUPPORT_PHONE || '',
    COURIER_PROVIDERS: process.env.COURIER_PROVIDERS || 'mock',
    // Decisions 25 Nov 2026: no delivery markup at launch; cover rules use each courier's written figure.
    DELIVERY_FEE_MARKUP_NGN: process.env.DELIVERY_FEE_MARKUP_NGN || '0',
    COURIER_UNKNOWN_CAP_NGN: process.env.COURIER_UNKNOWN_CAP_NGN || '',
    SHIPBUBBLE_LIABILITY_CAP_NGN: process.env.SHIPBUBBLE_LIABILITY_CAP_NGN || '',
    FEZ_BASE_URL: process.env.FEZ_BASE_URL || 'https://apisandbox.fezdelivery.co/v1',
    // Fez secrets are only required once Fez is switched on, so a deploy without them still succeeds.
    ...((process.env.COURIER_PROVIDERS ?? '').split(',').map(s => s.trim()).includes('fez')
      ? { FEZ_USER_ID: secret('FEZ_USER_ID'), FEZ_PASSWORD: secret('FEZ_PASSWORD'), FEZ_SECRET_KEY: secret('FEZ_SECRET_KEY') } : {}),
    COURIER_MOCK_SECRET: secret('COURIER_MOCK_SECRET'),
    MESSAGING_PROVIDER: process.env.MESSAGING_PROVIDER || 'mock',
    MESSAGING_SMS_URL: process.env.MESSAGING_SMS_URL || '',
    MESSAGING_VOICE_URL: process.env.MESSAGING_VOICE_URL || '',
    MESSAGING_API_KEY: secret('MESSAGING_API_KEY'),
    MESSAGING_USERNAME: process.env.MESSAGING_USERNAME || '',
    MESSAGING_VOICE_NUMBER: process.env.MESSAGING_VOICE_NUMBER || '',
    USSD_CODE: process.env.USSD_CODE || '*347*123#',
    MESSAGING_SENDER_ID: process.env.MESSAGING_SENDER_ID || 'Cleer',
    MESSAGING_INBOUND_SECRET: secret('MESSAGING_INBOUND_SECRET'),
  },
});
