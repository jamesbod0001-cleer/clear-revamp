import { defineFunction, secret } from '@aws-amplify/backend';

export const courierWebhook = defineFunction({
  name: 'courier-webhook',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 20,
  resourceGroupName: 'data',
  environment: {
    AMPLIFY_DATA_BUSINESS_ENV: process.env.AMPLIFY_DATA_BUSINESS_ENV || (process.env.AWS_BRANCH === 'main' || process.env.BRANCH_NAME === 'main' ? 'prod' : 'sandbox'),
    SHIPBUBBLE_BASE_URL: process.env.SHIPBUBBLE_BASE_URL || 'https://api.shipbubble.com',
    SHIPBUBBLE_API_KEY: secret('SHIPBUBBLE_API_KEY'),
    SHIPBUBBLE_CATEGORY_ID: process.env.SHIPBUBBLE_CATEGORY_ID || '0',
    SHIPBUBBLE_SERVICE_CODES: process.env.SHIPBUBBLE_SERVICE_CODES || '',
    CLEER_SUPPORT_PHONE: process.env.CLEER_SUPPORT_PHONE || '',
    COURIER_PROVIDERS: process.env.COURIER_PROVIDERS || 'mock',
    COURIER_MOCK_SECRET: secret('COURIER_MOCK_SECRET'),
  },
});
