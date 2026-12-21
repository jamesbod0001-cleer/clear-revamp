import { appendDeliveryEvent } from './proof-chain';
import { createActivityRecord } from './activity.utils';
import { listAll } from './list-all';
import { replacePickupCode } from './rider-web';
import { settleTripBack } from './rider-trip-back';

/**
 * The return code (CEO, 21 Dec 2026). When the rider couldn't deliver, the seller's code is replaced with a new one the
 * rider has never seen. The seller shows it only once the parcel is back in their hands, and the rider types it to
 * confirm the return: proof for both sides that the parcel really came back, and the rider isn't left waiting for the
 * seller to tap in the app. The seller can still confirm it themselves ("Item is back with me").
 */
export const RETURN_CODE_NOTE = 'Return code made';

type Ev = { type: string; note?: string | null; occurredAt?: string | null; createdAt?: string | null };
const t = (e: Ev) => Date.parse(e.occurredAt ?? e.createdAt ?? '') || 0;

/** A return code was made after the latest failed delivery (an old pickup code never counts as one). */
export function returnCodeLive(events: Ev[]): boolean {
  const failed = events.filter(e => e.type === 'NOT_DELIVERED').sort((a, b) => t(a) - t(b)).at(-1);
  return !!failed && events.some(e => e.type === 'ADMIN_NOTE' && e.note === RETURN_CODE_NOTE && t(e) >= t(failed));
}

export async function makeReturnCode(client: any, s: any, codeKey: string): Promise<boolean> {
  if (!codeKey) return false;
  const code = await replacePickupCode(client, s, codeKey);
  if (!code) return false;
  await appendDeliveryEvent(client, s, { type: 'ADMIN_NOTE', source: 'SYSTEM', note: RETURN_CODE_NOTE });
  await createActivityRecord(client, s.sellerId, 'DELIVERY', 'Your return code', 'If the parcel comes back, open the delivery in Cleer. Check the parcel first, then show the rider your new 4-digit return code.', s.agreementId).catch(() => undefined);
  return true;
}

export const shipmentEvents = (client: any, shipmentId: string) =>
  listAll<any>(nextToken => client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId }, { nextToken }));

/**
 * After the shipment is marked RETURNED (by the seller's tap or the rider's return code): the proof event, then either
 * the trip-back settlement or, when that doesn't apply, a message to the buyer that staff will be in touch.
 */
export async function parcelBack(client: any, s: any, agreement: any, actorId: string, source: string, mediaKeys?: string[]): Promise<number | null> {
  await appendDeliveryEvent(client, s, { type: 'RETURNED', source, actorId, ...(mediaKeys ? { mediaKeys } : {}) });
  const events = await shipmentEvents(client, s.id);
  const riderFee = s.riderFeeAgreementId ? Number((await client.models.Agreement.get({ id: s.riderFeeAgreementId })).data?.amount ?? 0) : 0;
  const tripBack = await settleTripBack(client, agreement, s, events, actorId, riderFee);
  if (tripBack == null && agreement?.senderId) await createActivityRecord(client, agreement.senderId, 'DELIVERY', 'Parcel back with the seller',
    'The rider couldn’t deliver, so the parcel went back to the seller. Your money stays held. Cleer will contact you about delivering it again or cancelling.', agreement.id).catch(() => undefined);
  return tripBack;
}
