import { listAll } from './list-all';
import { appendDeliveryEvent } from './proof-chain';
import { startInspection } from './inspection';
import { holdRelease } from './dispute-holds';
import type { CourierUpdate } from './providers/courier-provider';
import { ShipbubbleCourier } from './providers/shipbubble';

const open = ['BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY'];
const order = [...open, 'DELIVERED'];
const eventFor: Record<string, string> = { PICKED_UP: 'PICKED_UP', IN_TRANSIT: 'LOCATION', OUT_FOR_DELIVERY: 'OUT_FOR_DELIVERY',
  DELIVERED: 'DELIVERED', FAILED: 'FAILED', CANCELLED: 'CANCELLED' };

/** A provider delivery scan starts a review window. Buyer confirmation remains separate. */
export async function applyCourierStatus(client: any, shipment: any, provider: string, update: CourierUpdate) {
  const ref = await client.models.Shipment.get({ id: shipment.id });
  if (ref.errors?.length) throw new Error('Shipment lookup failed');
  const s = ref.data;
  if (!s || s.provider !== provider || s.providerRef !== update.providerRef || s.externalTracking ||
      s.method !== 'COURIER' || ![...open, 'DELIVERED'].includes(s.status)) return;
  const terminal = ['CANCELLED', 'FAILED'].includes(update.status);
  if (terminal ? s.status === 'DELIVERED' : order.indexOf(update.status) < order.indexOf(s.status)) return;
  const ag = await client.models.Agreement.get({ id: s.agreementId });
  if (ag.errors?.length) throw new Error('Shipment agreement lookup failed');
  const agreement = ag.data;
  if (!agreement || agreement.activeShipmentId !== s.id ||
      !['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'DISPUTED'].includes(agreement.status)) return;
  if (terminal) {
    await holdRelease(client, agreement, 'COURIER_FAILED', `COURIER:${provider}`);
    const id = `courier-exception-${s.id}`;
    const r = await client.models.ExceptionCase.create({ id, kind: 'COURIER_LOST', severity: 'HIGH', status: 'OPEN',
      agreementId: agreement.id, summary: `${provider} reported ${update.status.toLowerCase()}`,
      suggestedAction: 'Check the courier record and contact both parties before moving funds.', createdAt: new Date().toISOString() });
    if (r.errors?.length) {
      const old = await client.models.ExceptionCase.get({ id });
      if (old.errors?.length || !old.data) throw new Error('Courier exception could not be saved');
    }
  }
  if (s.status !== update.status) {
    const written = await client.graphql({
      query: 'mutation CourierStatus($input: UpdateShipmentInput!, $condition: ModelShipmentConditionInput) { updateShipment(input: $input, condition: $condition) { id } }',
      variables: {
        input: { id: s.id, status: update.status, ...(update.status === 'DELIVERED' ? { deliveredAt: update.occurredAt } : {}) },
        condition: { status: { eq: s.status }, providerRef: { eq: s.providerRef } },
      },
    });
    if (written.errors?.length || !written.data?.updateShipment?.id) {
      const current = await client.models.Shipment.get({ id: s.id });
      if (current.errors?.length || current.data?.status === s.status) throw new Error('Courier status could not be saved');
      return;
    }
    await appendDeliveryEvent(client, s, { type: eventFor[update.status], source: 'COURIER_API', note: update.note,
      lat: update.lat, lng: update.lng, occurredAt: update.occurredAt });
  }
  if (update.status === 'DELIVERED' && agreement.status === 'IN_PROGRESS' && !agreement.autoReleaseBlocked) {
    await startInspection(client, agreement, `COURIER:${provider}`, { deliveryMethod: 'COURIER' });
  }
}

export async function syncShipbubbleTracking(client: any, courier: Pick<ShipbubbleCourier, 'trackMany'>) {
  const failures: unknown[] = [];
  const seen = new Set<string>();
  for (const status of open) {
    const shipments = await listAll<any>(nextToken => client.models.Shipment.shipmentsByStatus({ status }, {
      filter: { provider: { eq: 'shipbubble' }, providerRef: { attributeExists: true } }, nextToken,
    }));
    const eligible = shipments.filter(s => s.provider === 'shipbubble' && typeof s.providerRef === 'string' && !s.externalTracking && !seen.has(s.id));
    for (const s of eligible) seen.add(s.id);
    for (let i = 0; i < eligible.length; i += 50) {
      const batch = eligible.slice(i, i + 50);
      try {
        const updates = await courier.trackMany([...new Set<string>(batch.map(s => s.providerRef))]);
        for (const s of batch) {
          const update = updates.find(u => u.providerRef === s.providerRef);
          if (update) {
            try { await applyCourierStatus(client, s, 'shipbubble', update); }
            catch (error) { failures.push(error); }
          }
        }
      } catch (error) {
        failures.push(error);
      }
    }
  }
  if (failures.length) throw new AggregateError(failures, 'Some courier tracking updates failed');
}

/**
 * Polls couriers that have no batch endpoint or reliable webhooks (Fez sends none in sandbox), one shipment at a time.
 * Capped per run so the scheduled job stays short; the oldest open shipments are checked first.
 */
export async function syncTrackedShipments(client: any, providerName: string, courier: { track(ref: string): Promise<CourierUpdate | null> }, maxPerRun = 100) {
  const failures: unknown[] = [];
  const due: any[] = [];
  for (const status of open) {
    const shipments = await listAll<any>(nextToken => client.models.Shipment.shipmentsByStatus({ status }, {
      filter: { provider: { eq: providerName }, providerRef: { attributeExists: true } }, nextToken,
    }));
    due.push(...shipments.filter(s => s.provider === providerName && typeof s.providerRef === 'string' && !s.externalTracking));
  }
  due.sort((a, b) => String(a.createdAt ?? '').localeCompare(String(b.createdAt ?? '')));
  for (const s of due.slice(0, maxPerRun)) {
    try {
      const update = await courier.track(s.providerRef);
      if (update && update.providerRef === s.providerRef) await applyCourierStatus(client, s, providerName, update);
    } catch (error) {
      failures.push(error);
    }
  }
  if (failures.length) throw new AggregateError(failures, `Some ${providerName} tracking updates failed`);
}
