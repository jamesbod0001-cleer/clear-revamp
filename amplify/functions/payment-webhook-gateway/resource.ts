import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv } from '../shared/business-env';
const sharedRouting = process.env.FLW_SHARED_WEBHOOK_ENABLED === 'true';
if (sharedRouting && !process.env.MAIN_FLUTTERWAVE_WEBHOOK_URL) {
  throw new Error('Explicitly enabled shared routing requires a main webhook destination.');
}
export const paymentWebhookGateway = defineFunction({
  name: 'payment-webhook-gateway', entry: './handler.ts', runtime: 24, timeoutSeconds: 30, resourceGroupName: 'data',
  environment: { FLW_SECRET_HASH: secret(resolveBusinessEnv() === 'prod' ? 'FLW_LIVE_SECRET_HASH' : 'FLW_SECRET_HASH'),
    FLW_SHARED_WEBHOOK_ENABLED: String(sharedRouting),
    MAIN_WEBHOOK_URL: sharedRouting ? process.env.MAIN_FLUTTERWAVE_WEBHOOK_URL! : '' },
});
