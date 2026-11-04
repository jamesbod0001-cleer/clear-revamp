import type { APIGatewayProxyHandlerV2 } from 'aws-lambda';
import { routePaymentWebhook } from '../shared/payment-webhook-routing';
export const handler: APIGatewayProxyHandlerV2 = async event => {
  const result = await routePaymentWebhook(event, { secret: process.env.FLW_SECRET_HASH,
    mainUrl: process.env.MAIN_WEBHOOK_URL, testingUrl: process.env.TESTING_WEBHOOK_URL });
  if (result.statusCode === 503) console.error('PAYMENT_WEBHOOK_ROUTING_FAILED');
  return result;
};
