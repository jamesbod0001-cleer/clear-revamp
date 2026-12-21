import { appendDeliveryEvent } from './proof-chain';
import { endRiderExtra } from './rider-extra';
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
  // The second trip didn't happen: an extra the buyer paid goes back in full (rider-extra.ts).
  await endRiderExtra(client, s.id, actorId).catch(() => undefined);
  const tripBack = await settleTripBack(client, agreement, s, events, actorId, riderFee);
  if (tripBack == null && agreement?.senderId) await createActivityRecord(client, agreement.senderId, 'DELIVERY', 'Parcel back with the seller',
    'The rider couldn’t deliver, so the parcel went back to the seller. Your money stays held. Cleer will contact you about delivering it again or cancelling.', agreement.id).catch(() => undefined);
  return tripBack;
}

/** Kept as an ADMIN_NOTE when the rider is at the seller's with the returned parcel (with their location). */
export const RIDER_AT_SELLER_NOTE = 'Rider at the seller with the return';

const afterLastFailure = (events: Ev[]) => {
  const failed = events.filter(e => e.type === 'NOT_DELIVERED').sort((a, b) => t(a) - t(b)).at(-1);
  return failed ? events.filter(e => t(e) >= t(failed)) : [];
};
/** Delivery attempts that failed so far. */
export const attemptsFailed = (events: Ev[]) => events.filter(e => e.type === 'NOT_DELIVERED').length;
/** When the rider last said they were at the buyer's gate on this attempt (null if they haven't). */
export function atDoorSince(events: Ev[]): number | null {
  const lastFail = Math.max(0, ...events.filter(e => e.type === 'NOT_DELIVERED').map(t));
  const door = events.filter(e => e.type === 'AT_DOOR' && t(e) >= lastFail).map(t);
  return door.length ? Math.max(...door) : null;
}
/** When the rider said they were at the seller's with the return, after the latest failed attempt. */
export function atSellerSince(events: Ev[]): number | null {
  const at = afterLastFailure(events).filter(e => e.type === 'ADMIN_NOTE' && e.note === RIDER_AT_SELLER_NOTE).map(t);
  return at.length ? Math.min(...at) : null;
}

/**
 * Returns that stall (run every few minutes). Still "returning" after RULES.deliveryReturns.returnStuckMs: the rider is
 * texted, the seller told and staff get a case. After returnLostMs: a HIGH case to treat it as lost. Each case has a
 * fixed id, so nobody is told twice.
 */
export async function watchRiderReturns(client: any, now = Date.now(), text?: (phone: string, body: string) => Promise<unknown>) {
  const { RULES } = await import('./rules');
  const rows = await listAll<any>(nextToken => client.models.Shipment.shipmentsByStatus({ status: 'RETURNING' }, { nextToken }));
  for (const s of rows) {
    if (s.method !== 'RIDER') continue;
    try {
      const events = await shipmentEvents(client, s.id);
      const failed = events.filter((e: any) => e.type === 'NOT_DELIVERED').map(t);
      if (!failed.length) continue;
      const since = Math.max(...failed), age = now - since;
      const make = async (id: string, severity: string, summary: string, action: string) => {
        const r = await client.models.ExceptionCase.create({ id, kind: 'RETURN_REVIEW', severity, status: 'OPEN', agreementId: s.agreementId, userId: s.sellerId, summary, suggestedAction: action, createdAt: new Date(now).toISOString() });
        return !r.errors?.length && !!r.data;
      };
      if (age >= RULES.deliveryReturns.returnLostMs) {
        if (await make(`RETURN-LOST-${s.id}`, 'HIGH', `Parcel not back with the seller ${Math.round(age / 3_600_000)} hours after the failed delivery`,
          'Treat it as lost: call the rider and the seller now. If the rider can’t produce it, hold the rider’s pay, refund the buyer and record the loss against the rider.'))
          await createActivityRecord(client, s.sellerId, 'DELIVERY', 'Your parcel isn’t back yet', 'Cleer is treating it as missing and is calling the rider now.', s.agreementId).catch(() => undefined);
      } else if (age >= RULES.deliveryReturns.returnStuckMs) {
        if (await make(`RETURN-STUCK-${s.id}`, 'MEDIUM', `Return not confirmed ${Math.round(age / 3_600_000)} hours after the failed delivery`, 'Call the rider and the seller to find where the parcel is.')) {
          await createActivityRecord(client, s.sellerId, 'DELIVERY', 'Is your parcel back?', 'The rider hasn’t confirmed returning it. When it’s in your hands, show the rider your return code, or tap “Item is back with me”.', s.agreementId).catch(() => undefined);
          if (s.riderPhone && text) await text(s.riderPhone, `Cleer: job ${s.riderRef ?? ''} - please take the parcel back to the seller now and type their return code on your job page.`).catch(() => undefined);
        }
      }
    } catch { /* one return's failure never stops the others; tried again next run */ }
  }
}
