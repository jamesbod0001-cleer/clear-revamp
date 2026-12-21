import { deploymentPublicWebBase } from '../shared/public-web-base';
import { pinpointAppId, notificationFromEmail, messagingProvider, termiiSmsEnv } from '../../config';
import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv } from '../shared/business-env';

export const dispatchActivityNotification = defineFunction({
    name: 'dispatch-activity-notification',
    entry: './handler.ts',
    runtime: 24,
    resourceGroupName: 'data',
    environment: {
        AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
        NOTIFICATION_FROM_EMAIL: notificationFromEmail(),
        PUBLIC_WEB_BASE: deploymentPublicWebBase(),
        MESSAGING_PROVIDER: messagingProvider(),
        ...termiiSmsEnv(secret),
        MESSAGING_USERNAME: process.env.MESSAGING_USERNAME || '',
        MESSAGING_SENDER_ID: process.env.MESSAGING_SENDER_ID || 'Cleer',
        MESSAGING_SMS_URL: process.env.MESSAGING_SMS_URL || '',
        MESSAGING_API_KEY: secret('MESSAGING_API_KEY'),
        // The key on a guest buyer's tracking link (shared/guest-texts.ts).
        HANDOVER_CODE_KEY: secret('HANDOVER_CODE_KEY'),
        WHATSAPP_NOTIFICATIONS_ENABLED: process.env.WHATSAPP_NOTIFICATIONS_ENABLED ?? 'false',
        WA_TPL_UPDATE: process.env.WA_TPL_UPDATE ?? '',
        // The update template with the deal's card as its picture header, once Meta approves it (docs/WHATSAPP-TERMII.md).
        ...(process.env.WA_TPL_UPDATE_CARD ? { WA_TPL_UPDATE_CARD: process.env.WA_TPL_UPDATE_CARD } : {}),
        // Signs the deal cards' addresses (shared/wa-card.ts). Empty: the cards go without the deal's amount.
        WA_CARD_KEY: process.env.WHATSAPP_DEAL_CARDS === 'true' ? secret('WA_CARD_KEY') : '',
        // In-chat buttons on seller alerts (WA-Chat-Seller) only when the WhatsApp assistant itself is on.
        WHATSAPP_SUPPORT_ENABLED: process.env.WHATSAPP_ASSISTANT_ENABLED === 'true' && process.env.WHATSAPP_NOTIFICATIONS_ENABLED === 'true' ? 'true' : 'false',
        WHATSAPP_PROVIDER: process.env.WHATSAPP_PROVIDER ?? 'meta',
        WHATSAPP_TERMII_BASE_URL: process.env.WHATSAPP_TERMII_BASE_URL ?? '',
        WHATSAPP_PHONE_NUMBER_ID: process.env.WHATSAPP_PHONE_NUMBER_ID ?? '',
        WHATSAPP_API_KEY: process.env.WHATSAPP_NOTIFICATIONS_ENABLED === 'true' ? secret('WHATSAPP_API_KEY') : '',
        PINPOINT_APP_ID: pinpointAppId(),
        PINPOINT_REGION: 'eu-west-1'
    }
});
