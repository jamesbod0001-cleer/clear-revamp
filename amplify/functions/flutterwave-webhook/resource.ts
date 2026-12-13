import { hostedCardsEnabled } from '../shared/payment-capabilities';
import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv, idRequiredFromDayOne } from '../shared/business-env';

export const flutterwaveWebhook = defineFunction({
    name: 'flutterwave-webhook',
    entry: './handler.ts',
    runtime: 24,
    timeoutSeconds: 15,
    resourceGroupName: 'data',
    environment: {
      ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
        // This makes the secret available as an environment variable in the handler
        FLW_SECRET_HASH: secret(resolveBusinessEnv() === 'prod' ? 'FLW_LIVE_SECRET_HASH' : 'FLW_SECRET_HASH'),
        FLW_PROD_CLIENT_ID: secret('FLW_PROD_CLIENT_ID'),
        FLW_PROD_CLIENT_SECRET: secret('FLW_PROD_CLIENT_SECRET'),
        FLW_SANDBOX_CLIENT_ID: secret('FLW_SANDBOX_CLIENT_ID'),
        FLW_SANDBOX_CLIENT_SECRET: secret('FLW_SANDBOX_CLIENT_SECRET'),
        ...(hostedCardsEnabled() ? { FLW_V3_WEBHOOK_HASH: secret(resolveBusinessEnv() === 'prod' ? 'FLW_V3_LIVE_WEBHOOK_HASH' : 'FLW_V3_WEBHOOK_HASH') } : {}),
        ...(hostedCardsEnabled() ? { FLW_V3_SECRET_KEY: secret(resolveBusinessEnv() === 'prod' ? 'FLW_V3_LIVE_SECRET_KEY' : 'FLW_V3_SECRET_KEY') } : {}),
        AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv()
    }
});
