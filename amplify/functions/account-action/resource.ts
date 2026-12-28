import { defineFunction, secret } from '@aws-amplify/backend';
import { messagingProvider, notificationFromEmail, termiiSmsEnv } from '../../config';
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
    // Texts to the account's own number: a new sign-in, a lock, a requested phone change (Termii when it is the provider).
    ...(messagingProvider() === 'termii' ? { MESSAGING_PROVIDER: 'termii', ...termiiSmsEnv(secret) } : {}),
    ...(notificationFromEmail() ? { NOTIFICATION_FROM_EMAIL: notificationFromEmail() } : {}),
  },
});
