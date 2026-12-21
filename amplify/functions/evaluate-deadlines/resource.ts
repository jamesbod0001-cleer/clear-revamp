import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv, idRequiredFromDayOne, courierKeyMode, practiceCourierOnLive } from '../shared/business-env';

export const evaluateDeadlines = defineFunction({
    name: 'evaluate-deadlines',
    entry: './handler.ts',
    runtime: 24,
    resourceGroupName: 'data',
    timeoutSeconds: 300, // 5 minutes max
    environment: {
    DELIVERY_FOLLOWUPS_ENABLED: process.env.DELIVERY_FOLLOWUPS_ENABLED ?? 'false',
      ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
        AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
        // Opens the buyer's sealed address to book a return the seller has paid for (shared/return-shipping.ts).
        HANDOVER_CODE_KEY: secret('HANDOVER_CODE_KEY'),
        COURIER_PROVIDERS: process.env.COURIER_PROVIDERS || 'mock',
        // Sellers' 8pm WhatsApp summaries (shared/wa-bot/daily-summary.ts), only with Cleer's WhatsApp line on Termii and an
        // approved template: WA_TPL_DAILY (cleer_daily_summary) once approved, else the deal update template.
        ...(process.env.WHATSAPP_NOTIFICATIONS_ENABLED === 'true' && process.env.WHATSAPP_PROVIDER === 'termii' && (process.env.WA_TPL_DAILY || process.env.WA_TPL_UPDATE) ? {
            ...(process.env.WA_TPL_DAILY ? { WA_TPL_DAILY: process.env.WA_TPL_DAILY } : {}), WA_TPL_UPDATE: process.env.WA_TPL_UPDATE ?? '',
            WHATSAPP_PROVIDER: 'termii', WHATSAPP_TERMII_BASE_URL: process.env.WHATSAPP_TERMII_BASE_URL ?? '',
            WHATSAPP_PHONE_NUMBER_ID: process.env.WHATSAPP_PHONE_NUMBER_ID ?? '', WHATSAPP_API_KEY: secret('WHATSAPP_API_KEY'),
        } : {}),
        ...(practiceCourierOnLive() ? { PRACTICE_COURIER_ON_LIVE: 'true' } : {}),
        ...(process.env.COURIER_PROVIDERS?.split(',').some(name => name.trim() === 'shipbubble') ? {
            SHIPBUBBLE_API_KEY: secret('SHIPBUBBLE_API_KEY'),
            SHIPBUBBLE_KEY_MODE: courierKeyMode(),
            SHIPBUBBLE_BASE_URL: process.env.SHIPBUBBLE_BASE_URL || 'https://api.shipbubble.com',
            // Returns booked by this job use the same package category and contact phone as delivery-action.
            ...(process.env.SHIPBUBBLE_CATEGORY_ID ? { SHIPBUBBLE_CATEGORY_ID: process.env.SHIPBUBBLE_CATEGORY_ID } : {}),
            ...(process.env.SHIPBUBBLE_SERVICE_CODES ? { SHIPBUBBLE_SERVICE_CODES: process.env.SHIPBUBBLE_SERVICE_CODES } : {}),
            ...(process.env.CLEER_SUPPORT_PHONE ? { CLEER_SUPPORT_PHONE: process.env.CLEER_SUPPORT_PHONE } : {}),
        } : {}),
        // Fez is polled for status; its secrets are only required once fez is switched on.
        ...(process.env.COURIER_PROVIDERS?.split(',').some(name => name.trim() === 'fez') ? {
            FEZ_USER_ID: secret('FEZ_USER_ID'),
            FEZ_PASSWORD: secret('FEZ_PASSWORD'),
            FEZ_BASE_URL: process.env.FEZ_BASE_URL || 'https://apisandbox.fezdelivery.co/v1',
        } : {})
    }
});
