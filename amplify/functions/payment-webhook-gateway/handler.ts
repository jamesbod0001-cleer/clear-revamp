import type { APIGatewayProxyHandlerV2 } from 'aws-lambda';
import { paymentWebhookConfig, routePaymentWebhook } from '../shared/payment-webhook-routing';
export const handler: APIGatewayProxyHandlerV2 = async event => {
  const result = await routePaymentWebhook(event, paymentWebhookConfig());
  if (result.statusCode === 503) console.error('PAYMENT_WEBHOOK_ROUTING_FAILED');
  return result;
};
