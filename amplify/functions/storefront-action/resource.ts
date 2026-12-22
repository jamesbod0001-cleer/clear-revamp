import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv, idRequiredFromDayOne } from '../shared/business-env';
import { deploymentPublicWebBase } from '../shared/public-web-base';

export const storefrontAction = defineFunction({
  name: 'storefront-action',
  entry: './handler.ts',
  runtime: 24,
  // Reading a picture for Import products can take the model up to 10 seconds.
  timeoutSeconds: 25,
  resourceGroupName: 'data',
  environment: {
    ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
    // Checks the courier price a buyer chose, so it goes on the deal in the same write that creates it.
    HANDOVER_CODE_KEY: secret('HANDOVER_CODE_KEY'),
    // Shop links in Ava's test chat (Sell on WhatsApp → Try Ava yourself).
    PUBLIC_WEB_BASE: deploymentPublicWebBase(),
  },
});
