import { defineFunction } from '@aws-amplify/backend';
import { resolveBusinessEnv, idRequiredFromDayOne } from '../shared/business-env';

export const accountAction = defineFunction({
  name: 'account-action',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 20,
  resourceGroupName: 'data',
  environment: {
    ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
    NUMBER_RECOVERY_ENABLED: process.env.NUMBER_RECOVERY_ENABLED ?? 'false',
    // The account lock (shared/takeover-lock.ts). Off until it has been rehearsed on the testing deploy.
    TAKEOVER_LOCK_ENABLED: process.env.TAKEOVER_LOCK_ENABLED ?? 'false',
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
  },
});
