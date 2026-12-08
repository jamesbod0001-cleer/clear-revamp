import { hostedCardsEnabled } from '../shared/payment-capabilities';
import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv, idRequiredFromDayOne } from '../shared/business-env';

export const reconcileLedger = defineFunction({
  name: 'reconcile-ledger',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 600,
  memoryMB: 512,
  resourceGroupName: 'data',
  environment: {
    ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
    FLW_PROD_CLIENT_ID: secret('FLW_PROD_CLIENT_ID'),
    FLW_PROD_CLIENT_SECRET: secret('FLW_PROD_CLIENT_SECRET'),
    FLW_SANDBOX_CLIENT_ID: secret('FLW_SANDBOX_CLIENT_ID'),
    FLW_SANDBOX_CLIENT_SECRET: secret('FLW_SANDBOX_CLIENT_SECRET'),
    ...(hostedCardsEnabled() ? { FLW_V3_SECRET_KEY: secret(resolveBusinessEnv() === 'prod' ? 'FLW_V3_LIVE_SECRET_KEY' : 'FLW_V3_SECRET_KEY') } : {}),
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
  },
});
