import { defineFunction, secret } from '@aws-amplify/backend';

export const riderGateway = defineFunction({
  name: 'rider-gateway',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 15,
  resourceGroupName: 'data',
  environment: {
    AMPLIFY_DATA_BUSINESS_ENV: process.env.AMPLIFY_DATA_BUSINESS_ENV || (process.env.AWS_BRANCH === 'main' || process.env.BRANCH_NAME === 'main' ? 'prod' : 'sandbox'),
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
