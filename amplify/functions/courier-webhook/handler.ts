import type { LambdaFunctionURLHandler } from 'aws-lambda';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { Logger } from '@aws-lambda-powertools/logger';
import { env } from '$amplify/env/courier-webhook';
import type { Schema } from '../../data/resource';
import { courierByName } from '../shared/providers/courier-provider';
import { appendDeliveryEvent } from '../shared/proof-chain';
import { createActivityRecord } from '../shared/activity.utils';
import { startInspection } from '../shared/inspection';

const logger = new Logger({ serviceName: 'courier-webhook' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const ORDER = ['BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY', 'DELIVERED'];
const EVENT_FOR: Record<string, string> = { PICKED_UP: 'PICKED_UP', IN_TRANSIT: 'LOCATION', OUT_FOR_DELIVERY: 'OUT_FOR_DELIVERY', DELIVERED: 'DELIVERED', FAILED: 'FAILED', CANCELLED: 'CANCELLED', BOOKED: 'BOOKED' };

/** POST https://<function-url>/?provider=gig — one URL per provider, signature checked by the adapter. */
export const handler: LambdaFunctionURLHandler = async (event) => {
  const providerName = event.queryStringParameters?.provider;
  if (!providerName) return { statusCode: 400, body: 'provider required' };
  const raw = event.isBase64Encoded ? Buffer.from(event.body ?? '', 'base64').toString() : (event.body ?? '');
  let updates;
  try { updates = courierByName(providerName).parseWebhook(event.headers as any, raw); }
  catch (e: any) { logger.warn('rejected webhook', { providerName, e: e.message }); return { statusCode: 401, body: 'bad signature' }; }

  for (const u of updates) {
    const { data: [s] } = await client.models.Shipment.shipmentsByProviderRef({ providerRef: u.providerRef });
    if (!s || s.provider !== providerName) { logger.warn('unknown ref', { u }); continue; }
    if (['CONFIRMED', 'CANCELLED'].includes(s.status!)) continue;
    // Never move backwards (webhooks arrive out of order); location pings still recorded.
    const forward = ORDER.indexOf(u.status) > ORDER.indexOf(s.status!) || ['FAILED', 'CANCELLED'].includes(u.status);
    await appendDeliveryEvent(client, s, { type: EVENT_FOR[u.status] ?? 'LOCATION', source: 'COURIER_API', note: u.note, lat: u.lat, lng: u.lng, occurredAt: u.occurredAt, mediaKeys: u.podPhotoUrl ? [u.podPhotoUrl] : undefined });
    if (!forward) continue;
    await client.models.Shipment.update({ id: s.id, status: u.status as any, ...(u.status === 'DELIVERED' ? { deliveredAt: u.occurredAt } : {}) });
    if (u.status === 'DELIVERED') {
      // Courier POD alone is not buyer confirmation: start the auto-release window; buyer can still report.
      const { data: ag } = await client.models.Agreement.get({ id: s.agreementId });
      if (ag) await startInspection(client, ag, `COURIER:${providerName}`, { deliveryMethod: 'COURIER' }); // v6 shared rules
    }
    if (u.status === 'FAILED') {
      await client.models.Agreement.update({ id: s.agreementId, autoReleaseBlocked: true, autoReleaseBlockReason: 'COURIER_FAILED' });
      await client.models.ExceptionCase.create({ kind: 'COURIER_LOST', severity: 'HIGH', status: 'OPEN', agreementId: s.agreementId, summary: `${providerName} reported failed delivery (${u.providerRef})`, suggestedAction: 'Open courier claim; keep funds in escrow; contact both parties', createdAt: new Date().toISOString() });
    }
  }
  return { statusCode: 200, body: 'ok' };
};
