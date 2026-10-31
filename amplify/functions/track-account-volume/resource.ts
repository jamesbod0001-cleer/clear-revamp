import { defineFunction } from '@aws-amplify/backend';
import { resolveBusinessEnv } from '../shared/business-env';

export const trackAccountVolume = defineFunction({
  name: 'track-account-volume',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 30,
  resourceGroupName: 'data',
  environment: {
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
  },
});
