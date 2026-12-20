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
