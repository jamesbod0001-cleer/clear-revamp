import { pinpointAppId } from '../../config';
import { defineFunction } from '@aws-amplify/backend';

export const dispatchActivityNotification = defineFunction({
    name: 'dispatch-activity-notification',
    entry: './handler.ts',
    runtime: 24,
    resourceGroupName: 'data',
    environment: {
        PINPOINT_APP_ID: pinpointAppId(),
        PINPOINT_REGION: 'eu-west-1'
    }
});
