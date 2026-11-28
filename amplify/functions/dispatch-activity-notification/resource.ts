import { pinpointAppId } from '../../config';
import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv } from '../shared/business-env';

export const dispatchActivityNotification = defineFunction({
    name: 'dispatch-activity-notification',
    entry: './handler.ts',
    runtime: 24,
    resourceGroupName: 'data',
    environment: {
        AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
        NOTIFICATION_FROM_EMAIL: process.env.NOTIFICATION_FROM_EMAIL || '',
        PUBLIC_WEB_BASE: process.env.PUBLIC_WEB_BASE || 'https://cleerpayments.com',
        MESSAGING_PROVIDER: process.env.MESSAGING_PROVIDER || 'mock',
        MESSAGING_USERNAME: process.env.MESSAGING_USERNAME || '',
        MESSAGING_SENDER_ID: process.env.MESSAGING_SENDER_ID || 'Cleer',
        MESSAGING_SMS_URL: process.env.MESSAGING_SMS_URL || '',
        MESSAGING_API_KEY: secret('MESSAGING_API_KEY'),
        PINPOINT_APP_ID: pinpointAppId(),
        PINPOINT_REGION: 'eu-west-1'
    }
});
