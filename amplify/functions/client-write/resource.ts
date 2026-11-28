import { hostedCardsEnabled } from '../shared/payment-capabilities';
import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv } from '../shared/business-env';

export const clientWrite = defineFunction({
  name: 'client-write',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 20,
  resourceGroupName: 'data',
  environment: {
    FLW_PAYMENTS_READY: process.env.FLW_PAYMENTS_READY ?? 'false',
    PIN_ENFORCED: process.env.PIN_ENFORCED ?? 'false',
    FLW_PROD_CLIENT_ID: secret('FLW_PROD_CLIENT_ID'),
    FLW_PROD_CLIENT_SECRET: secret('FLW_PROD_CLIENT_SECRET'),
    FLW_SANDBOX_CLIENT_ID: secret('FLW_SANDBOX_CLIENT_ID'),
    FLW_SANDBOX_CLIENT_SECRET: secret('FLW_SANDBOX_CLIENT_SECRET'),
    ...(hostedCardsEnabled() ? { FLW_V3_SECRET_KEY: secret(resolveBusinessEnv() === 'prod' ? 'FLW_V3_LIVE_SECRET_KEY' : 'FLW_V3_SECRET_KEY') } : {}),
    FLW_HOSTED_CARDS_ENABLED: String(hostedCardsEnabled()),
    CHECKOUT_REDIRECT_HOSTS: process.env.CHECKOUT_REDIRECT_HOSTS ?? 'app.cleerpayments.com,cleerpayments.com',
    CHECKOUT_NO_EMAIL_DOMAIN: process.env.CHECKOUT_NO_EMAIL_DOMAIN ?? 'cleerpayments.com',
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
    PUBLIC_WEB_BASE: process.env.PUBLIC_WEB_BASE || 'https://cleerpayments.com',
  },
});
