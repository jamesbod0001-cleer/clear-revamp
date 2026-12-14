import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv, idRequiredFromDayOne, courierKeyMode, practiceCourierOnLive } from '../shared/business-env';

export const courierWebhook = defineFunction({
  name: 'courier-webhook',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 20,
  resourceGroupName: 'data',
  environment: {
    // A return's delivery scan refunds the buyer (shared/returns.ts), which reads the limits.
    ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
    SHIPBUBBLE_BASE_URL: process.env.SHIPBUBBLE_BASE_URL || 'https://api.shipbubble.com',
    SHIPBUBBLE_API_KEY: secret('SHIPBUBBLE_API_KEY'),
    SHIPBUBBLE_KEY_MODE: courierKeyMode(),
    SHIPBUBBLE_CATEGORY_ID: process.env.SHIPBUBBLE_CATEGORY_ID || '0',
    SHIPBUBBLE_SERVICE_CODES: process.env.SHIPBUBBLE_SERVICE_CODES || '',
    CLEER_SUPPORT_PHONE: process.env.CLEER_SUPPORT_PHONE || '',
    COURIER_PROVIDERS: process.env.COURIER_PROVIDERS || 'mock',
    ...(practiceCourierOnLive() ? { PRACTICE_COURIER_ON_LIVE: 'true' } : {}),
    COURIER_MOCK_SECRET: secret('COURIER_MOCK_SECRET'),
  },
});
