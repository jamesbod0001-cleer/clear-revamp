import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv, identitySandbox } from '../shared/business-env';

export const verifyIdentity = defineFunction({
  name: 'verify-identity',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 45,
  resourceGroupName: 'data',
  environment: {
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
    IDENTITY_PROVIDER: process.env.IDENTITY_PROVIDER || 'mock',
    IDENTITY_SANDBOX: identitySandbox(),
    IDENTITY_BASE_URL: process.env.IDENTITY_BASE_URL || '',
    IDENTITY_LIVENESS_PATH: process.env.IDENTITY_LIVENESS_PATH || '',
    DOJAH_BASE_URL: process.env.DOJAH_BASE_URL || '',
    DOJAH_APP_ID: process.env.DOJAH_APP_ID || '',
    ...(process.env.IDENTITY_PROVIDER === 'dojah' && process.env.DOJAH_SECRET_ID
      ? { DOJAH_SECRET_ID: process.env.DOJAH_SECRET_ID }
      : { IDENTITY_API_KEY: secret('IDENTITY_API_KEY'), IDENTITY_APP_ID: secret('IDENTITY_APP_ID') }),
    NIN_PEPPER: secret('NIN_PEPPER'),
  },
});
