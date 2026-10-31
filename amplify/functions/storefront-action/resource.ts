import { defineFunction } from '@aws-amplify/backend';

export const storefrontAction = defineFunction({
  name: 'storefront-action',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 15,
  resourceGroupName: 'data',
  environment: {
    AMPLIFY_DATA_BUSINESS_ENV: process.env.AMPLIFY_DATA_BUSINESS_ENV || (process.env.AWS_BRANCH === 'main' || process.env.BRANCH_NAME === 'main' ? 'prod' : 'sandbox'),
  },
});
