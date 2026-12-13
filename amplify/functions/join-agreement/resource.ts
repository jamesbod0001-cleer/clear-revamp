import { defineFunction } from '@aws-amplify/backend';
import { idRequiredFromDayOne } from '../shared/business-env';

export const joinAgreement = defineFunction({
    name: 'join-agreement',
    entry: './handler.ts',
    timeoutSeconds: 15, // Give it a little extra time in case there are many milestones
    runtime: 24,
    resourceGroupName: 'data',
    environment: { ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne() },
});
