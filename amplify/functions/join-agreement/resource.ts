import { defineFunction } from '@aws-amplify/backend';
import { idRequiredFromDayOne } from '../shared/business-env';

export const joinAgreement = defineFunction({
    name: 'join-agreement',
    entry: './handler.ts',
    timeoutSeconds: 15, // Give it a little extra time in case there are many milestones
    runtime: 24,
    resourceGroupName: 'data',
    // The account lock (shared/takeover-lock.ts): a locked account can't join a deal as the one paid.
    environment: { ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(), TAKEOVER_LOCK_ENABLED: process.env.TAKEOVER_LOCK_ENABLED ?? 'false' },
});
