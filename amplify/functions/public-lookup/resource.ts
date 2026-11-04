import { hostedCardsEnabled } from '../shared/payment-capabilities';
import { defineFunction } from '@aws-amplify/backend';
import { resolveBusinessEnv } from '../shared/business-env';

export const publicLookup = defineFunction({
  name: 'public-lookup',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 10,
  resourceGroupName: 'data',
  environment: { FLW_PAYMENTS_READY: process.env.FLW_PAYMENTS_READY ?? 'false', FLW_HOSTED_CARDS_ENABLED: String(hostedCardsEnabled()), PUBLIC_WEB_BASE: process.env.PUBLIC_WEB_BASE || 'https://cleer.ng', MIN_APP_BUILD: process.env.MIN_APP_BUILD ?? '0', AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv() },
});
