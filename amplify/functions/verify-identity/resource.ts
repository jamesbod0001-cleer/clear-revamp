import { defineFunction, secret } from '@aws-amplify/backend';

export const verifyIdentity = defineFunction({
  name: 'verify-identity',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 30,
  resourceGroupName: 'data',
  environment: {
    AMPLIFY_DATA_BUSINESS_ENV: process.env.AMPLIFY_DATA_BUSINESS_ENV || (process.env.AWS_BRANCH === 'main' || process.env.BRANCH_NAME === 'main' ? 'prod' : 'sandbox'),
    IDENTITY_PROVIDER: process.env.IDENTITY_PROVIDER || 'mock',
    IDENTITY_BASE_URL: process.env.IDENTITY_BASE_URL || '',
    IDENTITY_LIVENESS_PATH: process.env.IDENTITY_LIVENESS_PATH || '',
    IDENTITY_API_KEY: secret('IDENTITY_API_KEY'),
    IDENTITY_APP_ID: secret('IDENTITY_APP_ID'),
    NIN_PEPPER: secret('NIN_PEPPER'),
  },
});
