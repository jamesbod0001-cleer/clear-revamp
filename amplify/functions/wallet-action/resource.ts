import { defineFunction } from '@aws-amplify/backend';
import { resolveBusinessEnv } from '../shared/business-env';

export const walletAction = defineFunction({
  name: 'wallet-action',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 15,
  resourceGroupName: 'data',
  environment: {
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
    // Stays off until a CBN-licensed partner, counsel and a pen test have signed off.
    WALLET_ENABLED: 'false',
    WALLET_PARTNER: '',
  },
});
