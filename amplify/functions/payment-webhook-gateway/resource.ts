import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv } from '../shared/business-env';
if (resolveBusinessEnv() === 'prod' && process.env.AWS_BRANCH === 'testing' && !process.env.MAIN_FLUTTERWAVE_WEBHOOK_URL) {
  throw new Error('Testing live payments require the existing main webhook URL for shared routing.');
}
export const paymentWebhookGateway = defineFunction({
  name: 'payment-webhook-gateway', entry: './handler.ts', runtime: 24, timeoutSeconds: 30, resourceGroupName: 'data',
  environment: { FLW_SECRET_HASH: secret(resolveBusinessEnv() === 'prod' ? 'FLW_LIVE_SECRET_HASH' : 'FLW_SECRET_HASH'),
    MAIN_WEBHOOK_URL: process.env.MAIN_FLUTTERWAVE_WEBHOOK_URL ?? '' },
});
