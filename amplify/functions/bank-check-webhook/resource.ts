import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv, idRequiredFromDayOne } from '../shared/business-env';

export const bankCheckWebhook = defineFunction({
  name: 'bank-check-webhook',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 20,
  resourceGroupName: 'data',
  environment: {
    // Reached through payment-settlement (the return's failure flag), which reads the account limits.
    ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
    BANK_CHECK_WEBHOOK_SECRET: secret('BANK_CHECK_WEBHOOK_SECRET'),
    FLW_PROD_CLIENT_ID: secret('FLW_PROD_CLIENT_ID'),
    FLW_PROD_CLIENT_SECRET: secret('FLW_PROD_CLIENT_SECRET'),
    FLW_SANDBOX_CLIENT_ID: secret('FLW_SANDBOX_CLIENT_ID'),
    FLW_SANDBOX_CLIENT_SECRET: secret('FLW_SANDBOX_CLIENT_SECRET'),
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
  },
});
