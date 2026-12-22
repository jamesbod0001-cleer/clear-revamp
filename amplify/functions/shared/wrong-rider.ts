import { appendDeliveryEvent } from './proof-chain';

/**
 * "This is not my rider" (prototype v2, dispatch dp1). The seller says the person who came to collect is not the rider
 * on the job. From then on no rider can record the pickup of this parcel (by the rider page, USSD, SMS, a call or
 * WhatsApp: rider-ops.ts asks here), Cleer support is alerted to call the seller, and the money stays held as it is.
 * The seller can still cancel this rider and send the parcel another way.
 */
export const WRONG_RIDER_NOTE = 'Seller: this is not my rider. Pickup stopped.';

/** Whether the seller stopped this parcel's pickup because the wrong person came for it. */
export const pickupStopped = (events: { type?: string | null; note?: string | null }[]) =>
  events.some(e => e.type === 'ISSUE' && e.note === WRONG_RIDER_NOTE);

export async function stopPickup(client: any, s: any, agreement: any, actorId: string, now = new Date().toISOString()) {
  await client.models.Shipment.update({ id: s.id, issueOpenAt: s.issueOpenAt ?? now } as any);
  await appendDeliveryEvent(client, s, { type: 'ISSUE', source: 'SELLER_APP', actorId, note: WRONG_RIDER_NOTE });
  // One alert per parcel, however often it is pressed.
  const id = `WRONG-RIDER-${s.id}`;
  if (!(await client.models.ExceptionCase.get({ id })).data) {
    await client.models.ExceptionCase.create({
      id, kind: 'OTHER', severity: 'HIGH', status: 'OPEN', userId: agreement.recipientId, agreementId: agreement.id,
      summary: `The seller says the person collecting deal #${agreement.shortCode ?? agreement.id} is not their rider (job ${s.riderRef ?? s.id}). The pickup is stopped.`,
      suggestedAction: 'Call the seller now. Check who came and whether the rider job is genuine. Help the seller cancel this rider and send the parcel another way if it is not safe.',
      createdAt: now,
    });
  }
  return { ok: true, pickupStopped: true };
}
