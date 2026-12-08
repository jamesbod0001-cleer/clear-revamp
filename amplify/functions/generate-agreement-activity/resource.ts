import { defineFunction } from '@aws-amplify/backend';
import { idRequiredFromDayOne } from '../shared/business-env';

export const generateAgreementActivity = defineFunction({
    name: 'generate-agreement-activity',
    entry: './handler.ts',
    runtime: 24,
    resourceGroupName: 'data',
    environment: { ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne() },
});
