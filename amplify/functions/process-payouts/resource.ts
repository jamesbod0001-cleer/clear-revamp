import { hostedCardsEnabled } from '../shared/payment-capabilities';
import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv, idRequiredFromDayOne } from '../shared/business-env';

export const processPayouts = defineFunction({
    name: 'process-payouts',
    entry: './handler.ts',
    runtime: 24,
    resourceGroupName: 'data',
    timeoutSeconds: 240,
    environment: {
      ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
        // What the bank charges to send money back to a buyer. Taken from the money returned, never paid by Cleer.
        // Left empty, the charge follows the bank's published tiers (RULES.payouts.sendCost). A number replaces them.
        REFUND_SEND_COST_NGN: process.env.REFUND_SEND_COST_NGN || '',
        // What the bank charges to send a seller's payout. Taken from the payout, never paid by Cleer. Same wiring.
        PAYOUT_SEND_COST_NGN: process.env.PAYOUT_SEND_COST_NGN || '',
        PAYOUT_REVIEW_THRESHOLD_NGN: process.env.PAYOUT_REVIEW_THRESHOLD_NGN || '',
        FLW_PROD_CLIENT_ID: secret('FLW_PROD_CLIENT_ID'),
        FLW_PROD_CLIENT_SECRET: secret('FLW_PROD_CLIENT_SECRET'),
        FLW_SANDBOX_CLIENT_ID: secret('FLW_SANDBOX_CLIENT_ID'),
        FLW_SANDBOX_CLIENT_SECRET: secret('FLW_SANDBOX_CLIENT_SECRET'),
        ...(hostedCardsEnabled() ? { FLW_V3_SECRET_KEY: secret(resolveBusinessEnv() === 'prod' ? 'FLW_V3_LIVE_SECRET_KEY' : 'FLW_V3_SECRET_KEY') } : {}),
        AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv()
    }
});
