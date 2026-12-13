import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv, idRequiredFromDayOne } from '../shared/business-env';

/** v5: resourceGroupName 'data' so the limit guard can read Agreement/User. */
export const flutterwaveProxy = defineFunction({
  name: 'flutterwave-proxy',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 25,
  resourceGroupName: 'data',
  environment: {
    ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
    FLW_PAYMENTS_READY: process.env.FLW_PAYMENTS_READY ?? 'false',
    FLW_PROD_CLIENT_ID: secret('FLW_PROD_CLIENT_ID'),
    FLW_PROD_CLIENT_SECRET: secret('FLW_PROD_CLIENT_SECRET'),
    FLW_SANDBOX_CLIENT_ID: secret('FLW_SANDBOX_CLIENT_ID'),
    FLW_SANDBOX_CLIENT_SECRET: secret('FLW_SANDBOX_CLIENT_SECRET'),
    LOCK_CLIENT_ACCESS: process.env.LOCK_CLIENT_ACCESS ?? 'false',
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
  },
});
