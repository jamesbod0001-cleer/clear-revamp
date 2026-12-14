import type { LambdaFunctionURLHandler } from 'aws-lambda';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { Logger } from '@aws-lambda-powertools/logger';
import { env } from '$amplify/env/courier-webhook';
import type { Schema } from '../../data/resource';
import { courierByName } from '../shared/providers/courier-provider';
import { applyCourierStatus } from '../shared/courier-status';

const logger = new Logger({ serviceName: 'courier-webhook' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

/** POST https://<function-url>/?provider=gig — one URL per provider, signature checked by the adapter. */
export const handler: LambdaFunctionURLHandler = async (event) => {
  const providerName = event.queryStringParameters?.provider;
  if (!providerName) return { statusCode: 400, body: 'provider required' };
  const raw = event.isBase64Encoded ? Buffer.from(event.body ?? '', 'base64').toString() : (event.body ?? '');
  let updates;
  try {
    const courier = courierByName(providerName);
    await courier.prepare?.(); // Dellyman's webhook secret is read from Secrets Manager
    updates = courier.parseWebhook(event.headers as any, raw);
  }
  catch (e: any) { logger.warn('rejected webhook', { providerName, e: e.message }); return { statusCode: 401, body: 'bad signature' }; }

  for (const u of updates) {
    const { data, errors } = await client.models.Shipment.shipmentsByProviderRef({ providerRef: u.providerRef });
    if (errors?.length) throw new Error('Courier reference lookup failed');
    const matching = data.filter(s => s.provider === providerName);
    if (matching.length !== 1) continue;
    await applyCourierStatus(client, matching[0], providerName, u);
  }
  return { statusCode: 200, body: 'ok' };
};
