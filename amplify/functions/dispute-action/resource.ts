import { defineFunction } from '@aws-amplify/backend';
import { resolveBusinessEnv } from '../shared/business-env';

export const disputeAction = defineFunction({
  name: 'dispute-action',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 20,
  resourceGroupName: 'data',
  environment: {
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
  },
});
