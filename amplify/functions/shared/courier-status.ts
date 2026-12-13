import { returnInfo } from './return-shipping';
import { moneyUpdate } from './payment-settlement';
import { listAll } from './list-all';
import { appendDeliveryEvent } from './proof-chain';
import { startInspection } from './inspection';
import { holdRelease } from './dispute-holds';
import { kindOf, canMove, courierName } from './delivery-rules';
import { createActivityRecord } from './activity.utils';
import { refundAfterReturn } from './returns';
import type { CourierUpdate } from './providers/courier-provider';
import { ShipbubbleCourier } from './providers/shipbubble';

const open = ['BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY'];
/**
 * A "delivered" scan is not the end: until the money is released the courier can still report a failed or returned
 * delivery, and that must stop the release. Delivered parcels are followed for this long after the scan.
 */
export const FOLLOW_AFTER_DELIVERY_MS = 14 * 86_400_000;
/** A courier's delivered record gives the buyer at least this long to check the item, whatever the seller's level. */
export const COURIER_RECORD_MIN_WINDOW_MS = 12 * 3_600_000;
const polled = (now = Date.now()) => [...open.map(status => ({ status })), { status: 'DELIVERED', since: new Date(now - FOLLOW_AFTER_DELIVERY_MS).toISOString() },
  // A failed parcel is followed back to the seller (createdAt is the best date every shipment has).
  { status: 'FAILED', since: new Date(now - FOLLOW_RETURN_MS).toISOString() }];
const eventFor: Record<string, string> = { PICKED_UP: 'PICKED_UP', IN_TRANSIT: 'LOCATION', OUT_FOR_DELIVERY: 'OUT_FOR_DELIVERY',
  DELIVERED: 'DELIVERED', FAILED: 'FAILED', CANCELLED: 'CANCELLED' };

/** A provider delivery scan starts a review window. Buyer confirmation remains separate. */
export async function applyCourierStatus(client: any, shipment: any, provider: string, update: CourierUpdate) {
  const ref = await client.models.Shipment.get({ id: shipment.id });
  if (ref.errors?.length) throw new Error('Shipment lookup failed');
  const s = ref.data;
  // Only deliveries Cleer booked with this courier take its updates; a seller's own waybill never does.
  if (s?.returnForDisputeId) return applyReturnStatus(client, s, provider, update);
  const kind = kindOf(s);
  if (s && s.status === 'FAILED' && s.provider === provider && s.providerRef === update.providerRef) return followReturn(client, s, update);
  if (!s || s.provider !== provider || s.providerRef !== update.providerRef || (kind !== 'COURIER_BOOKED' && kind !== 'COURIER_PRACTICE') ||
      ![...open, 'DELIVERED'].includes(s.status)) return;
  const terminal = ['CANCELLED', 'FAILED'].includes(update.status);
  // Same rules as every other writer: statuses only move forward, and only the way this kind allows. For a courier
  // booked through Cleer that includes a failed or returned report after a "delivered" scan.
  if (s.status !== update.status && !canMove(kind, s.status, update.status)) return;
  const ag = await client.models.Agreement.get({ id: s.agreementId });
  if (ag.errors?.length) throw new Error('Shipment agreement lookup failed');
  const agreement = ag.data;
  // A failure still counts while the release is being processed: the payout step honours the hold until it has paid.
  const open_ = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'DISPUTED', ...(terminal ? ['PROCESSING_RELEASE'] : [])];
  if (!agreement || agreement.activeShipmentId !== s.id || !open_.includes(agreement.status)) return;
  if (terminal) {
    await holdRelease(client, agreement, 'COURIER_FAILED', `COURIER:${provider}`);
    const id = `courier-exception-${s.id}`;
    const r = await client.models.ExceptionCase.create({ id, kind: 'COURIER_LOST', severity: 'HIGH', status: 'OPEN',
      agreementId: agreement.id, summary: `${provider} reported ${update.status.toLowerCase()}`,
      suggestedAction: 'Check the courier record and contact both parties before moving funds. The delivery money still counts as spent: once the courier’s refund has actually arrived, close the delivery with “courier refunded” so the buyer’s or seller’s courier payment is given back and a rebook doesn’t charge them twice.', createdAt: new Date().toISOString() });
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
    await tellCourierStatus(client, agreement, s, update.status);
  }
  // Runs on every check of a delivered parcel, so a "delivered" that arrived while the deal was held or in dispute
  // starts the buyer's full check period once that is over (startInspection only moves a deal that is IN_PROGRESS).
  if (update.status === 'DELIVERED' && agreement.status === 'IN_PROGRESS' && !agreement.autoReleaseBlocked) {
    const started = await startInspection(client, agreement, `COURIER:${provider}`, { deliveryMethod: 'COURIER', minWindowMs: kind === 'COURIER_BOOKED' ? COURIER_RECORD_MIN_WINDOW_MS : 0 });
    if (started.releaseEligibleAt && kind === 'COURIER_BOOKED' && agreement.recipientId) {
      await createActivityRecord(client, agreement.recipientId, 'DELIVERY', 'Courier delivered the item',
        `${courierName(s) ?? 'The courier'} recorded the delivery. You are paid when the buyer confirms, or when their check time ends, unless the courier reports a failed delivery or the buyer reports a problem.`, agreement.id).catch(() => undefined);
    }
  }
}

/**
 * A return booked through Cleer (shared/return-shipping.ts): its scans move only the return itself, and its delivery
 * at the seller refunds the buyer from the held money, once.
 */
async function applyReturnStatus(client: any, s: any, provider: string, update: CourierUpdate) {
  const terminal = ['FAILED', 'CANCELLED'].includes(update.status);
  if (s.provider !== provider || s.providerRef !== update.providerRef ||
      !([...open, 'DELIVERED'].includes(s.status) || (terminal && s.status === update.status))) return;
  if (s.status !== update.status) {
    if (!canMove('COURIER_BOOKED', s.status, update.status)) return;
    const written = await client.graphql({
      query: 'mutation ReturnStatus($input: UpdateShipmentInput!, $condition: ModelShipmentConditionInput) { updateShipment(input: $input, condition: $condition) { id } }',
      variables: { input: { id: s.id, status: update.status, ...(update.status === 'DELIVERED' ? { deliveredAt: update.occurredAt } : {}) }, condition: { status: { eq: s.status }, providerRef: { eq: s.providerRef } } },
    });
    if (written.errors?.length || !written.data?.updateShipment?.id) return;
    await appendDeliveryEvent(client, s, { type: eventFor[update.status], source: 'COURIER_API', note: update.note ? `Return · ${update.note}` : 'Return', lat: update.lat, lng: update.lng, occurredAt: update.occurredAt });
  }
  if (terminal) {
    const row = await client.models.Dispute.get({ id: s.returnForDisputeId });
    if (row.errors?.length) throw new Error('Return dispute lookup failed');
    const dispute = row.data;
    if (dispute?.returnState === 'BOOKED' && returnInfo(dispute).shipmentId === s.id) {
      await moneyUpdate(client, 'Dispute', { id: dispute.id, returnState: 'REVIEW' },
        { returnState: { eq: 'BOOKED' }, returnInfo: { eq: dispute.returnInfo } });
    }
    const id = `return-exception-${s.id}`;
    const filed = await client.models.ExceptionCase.create({ id, kind: 'RETURN_REVIEW', severity: 'HIGH', status: 'OPEN', agreementId: s.agreementId,
      summary: `${provider} reported the return ${update.status.toLowerCase()}`, suggestedAction: 'Check the courier refund before rebooking or decide the dispute.', createdAt: new Date().toISOString() });
    if (filed.errors?.length && !(await client.models.ExceptionCase.get({ id })).data) throw new Error('Return review could not be saved');
    return;
  }
  if (update.status !== 'DELIVERED') return;
  const [a, d] = await Promise.all([client.models.Agreement.get({ id: s.agreementId }), client.models.Dispute.get({ id: s.returnForDisputeId })]);
  if (a.data && d.data && returnInfo(d.data).shipmentId === s.id) await refundAfterReturn(client, a.data, d.data, `COURIER:${provider}`, 'SCAN');
}

/** How long a failed parcel is followed until the courier reports it back with the seller. */
export const FOLLOW_RETURN_MS = 30 * 86_400_000;
/**
 * A failed parcel on its way back: once the courier says it reached the seller, both sides hear it once and staff see
 * it on the case. Nothing moves money: the courier cost stays spent until a confirmed courier refund or a staff close.
 */
async function followReturn(client: any, s: any, update: CourierUpdate) {
  if (!update.returned || s.returnedAt) return;
  const at = update.occurredAt || new Date().toISOString();
  const written = await client.graphql({
    query: 'mutation CourierReturned($input: UpdateShipmentInput!, $condition: ModelShipmentConditionInput) { updateShipment(input: $input, condition: $condition) { id } }',
    variables: { input: { id: s.id, returnedAt: at }, condition: { status: { eq: 'FAILED' }, returnedAt: { attributeExists: false } } },
  });
  if (written.errors?.length || !written.data?.updateShipment?.id) return;
  await appendDeliveryEvent(client, s, { type: 'RETURNED', source: 'COURIER_API', note: update.note ?? 'Returned to the seller', occurredAt: at });
  const agreement = (await client.models.Agreement.get({ id: s.agreementId })).data;
  if (!agreement) return;
  const name = courierName(s) ?? 'The courier';
  if (agreement.recipientId) await createActivityRecord(client, agreement.recipientId, 'DELIVERY', 'Parcel back with you',
    `${name} says the parcel is back with you. Check it, then send it again or agree a cancellation with the buyer. Cleer is handling the courier cost.`, agreement.id).catch(() => undefined);
  if (agreement.senderId) await createActivityRecord(client, agreement.senderId, 'DELIVERY', 'Delivery failed. It went back to the seller',
    `${name} returned the parcel to the seller. Your money stays held. The seller can send it again, or you can agree to cancel.`, agreement.id).catch(() => undefined);
  const caseId = `courier-exception-${s.id}`;
  const old = (await client.models.ExceptionCase.get({ id: caseId })).data;
  if (old) await client.models.ExceptionCase.update({ id: caseId, summary: `${old.summary ?? ''} · back with the seller ${at.slice(0, 10)}`.slice(0, 500) }).catch(() => undefined);
}

/** Notes when Cleer last asked the courier, so the next run asks about the longest-waiting parcels first. */
const markPolled = (client: any, s: any) => client.models.Shipment.update({ id: s.id, lastPolledAt: new Date().toISOString() } as any).catch(() => undefined);
/** Parcels to ask a courier about: open ones, and delivered ones still within the follow-up time. Longest-waiting first. */
async function dueFor(client: any, providerName: string, kind = 'COURIER_BOOKED') {
  const due: any[] = [];
  for (const q of polled()) {
    const shipments = await listAll<any>(nextToken => client.models.Shipment.shipmentsByStatus({ status: q.status }, {
      filter: { provider: { eq: providerName }, providerRef: { attributeExists: true } }, nextToken,
    }));
    due.push(...shipments.filter(s => s.provider === providerName && typeof s.providerRef === 'string' && !s.externalTracking &&
      kindOf(s) === kind && !(s.status === 'FAILED' && s.returnedAt) && (!('since' in q) || String(s.deliveredAt ?? s.createdAt ?? '') >= q.since!)));
  }
  return due.sort((a, b) => String(a.lastPolledAt ?? '').localeCompare(String(b.lastPolledAt ?? '')));
}

export async function syncShipbubbleTracking(client: any, courier: Pick<ShipbubbleCourier, 'trackMany'>, maxPerRun = 500) {
  const failures: unknown[] = [];
  const due = (await dueFor(client, 'shipbubble')).slice(0, maxPerRun);
  for (let i = 0; i < due.length; i += 50) {
    const batch = due.slice(i, i + 50);
    try {
      const updates = await courier.trackMany([...new Set<string>(batch.map(s => s.providerRef))]);
      for (const s of batch) {
        await markPolled(client, s);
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
  if (failures.length) throw new AggregateError(failures, 'Some courier tracking updates failed');
}

/**
 * Polls couriers that have no batch endpoint or reliable webhooks (Fez sends none in sandbox), one shipment at a time.
 * Capped per run so the scheduled job stays short; the parcels asked about longest ago go first, so none is starved.
 */
export async function syncTrackedShipments(client: any, providerName: string, courier: { track(ref: string): Promise<CourierUpdate | null> }, maxPerRun = 100, kind = 'COURIER_BOOKED') {
  const failures: unknown[] = [];
  for (const s of (await dueFor(client, providerName, kind)).slice(0, maxPerRun)) {
    try {
      await markPolled(client, s);
      const update = await courier.track(s.providerRef);
      if (update && update.providerRef === s.providerRef) await applyCourierStatus(client, s, providerName, update);
    } catch (error) {
      failures.push(error);
    }
  }
  if (failures.length) throw new AggregateError(failures, `Some ${providerName} tracking updates failed`);
}

/** Both sides hear the courier's milestones in Cleer. A notice that cannot be sent never undoes the update. */
async function tellCourierStatus(client: any, agreement: any, s: any, status: string) {
  const name = courierName(s) ?? 'The courier';
  const notes: Record<string, [string, string, string, string] | undefined> = {
    PICKED_UP: ['Courier collected the parcel', `${name} has collected the item from the seller.`, 'Courier collected the parcel', `${name} has collected the item.`],
    OUT_FOR_DELIVERY: ['Out for delivery', `${name} is bringing your item today. Check it when it arrives.`, 'Out for delivery', `${name} is delivering the item to the buyer.`],
    FAILED: ['Delivery failed', `${name} reported that the delivery failed. The money stays held while Cleer checks with the courier.`, 'Delivery failed', `${name} reported that the delivery failed. The money stays held while Cleer checks. Cleer will contact you.`],
    CANCELLED: ['Delivery cancelled by the courier', `${name} cancelled this delivery. The money stays held while Cleer checks.`, 'Delivery cancelled by the courier', `${name} cancelled this delivery. Cleer will contact you about what happens next.`],
  };
  const n = notes[status];
  if (!n) return; // "delivered" has its own notice when the check period starts
  for (const [userId, heading, text] of [[agreement.senderId, n[0], n[1]], [agreement.recipientId, n[2], n[3]]] as const) {
    if (userId) await createActivityRecord(client, userId, 'DELIVERY', heading, text, agreement.id).catch(() => undefined);
  }
}
