import { createActivityRecord } from './activity.utils';
import { RULES, inspectionWindowMs, humanWindow } from './rules';
import { moveAgreement } from './agreement-state';
import { listAll } from './list-all';
import { kindOf, usesHandoverCode } from './delivery-rules';

/**
 * v6 · call whenever there is proof of delivery (handover code, courier POD, buyer "Collected" at the park).
 * Replaces the hard-coded 48h in delivery-action.markDelivered, rider-gateway and courier-webhook.
 *  - MEETUP → PROCESSING_RELEASE now (buyer inspected before giving the code).
 *  - Others → READY_FOR_RELEASE with releaseEligibleAt = now + window; reminders reset.
 */
export async function startInspection(client: any, agreement: any, actor: string, opts: { deliveryMethod?: string | null; minWindowMs?: number; codeUsed?: boolean; service?: boolean } = {}) {
  const method = opts.deliveryMethod ?? agreement.deliveryMethod ?? null;
  let sellerLevel: string | null = null;
  if (agreement.recipientId) {
    const { data: seller } = await client.models.User.get({ id: agreement.recipientId });
    sellerLevel = seller?.level ?? null;
  }
  const base = inspectionWindowMs({ deliveryMethod: method, isPerishable: !!agreement.isPerishable, sellerLevel, abroad: agreement.goodsDestination === 'shippedAbroad', codeUsed: opts.codeUsed === true });
  // Some proof (a courier's own delivered record) always gives the buyer a minimum time to check, even for a Gold seller.
  const windowMs = base === 0 ? 0 : Math.max(base, opts.minWindowMs ?? 0);
  const now = new Date();

  if (windowMs === 0) {
    if (!(await moveAgreement(client, agreement, 'PROCESSING_RELEASE', { releaseEligibleAt: now.toISOString(), inspectionWindowSec: 0, remindersSent: [] }, actor))) return { windowMs, releaseEligibleAt: null }; // a dispute beats proof of delivery
    if (agreement.senderId) await createActivityRecord(client, agreement.senderId, 'PAYMENT', 'Handed over · funds released', 'You gave your code after checking the item, so the money went to the seller straight away.', agreement.id);
    if (agreement.recipientId) await createActivityRecord(client, agreement.recipientId, 'PAYMENT', 'Payment released', 'The buyer confirmed the handover with their code. Your payout is on its way.', agreement.id);
    return { windowMs, releaseEligibleAt: now.toISOString() };
  }

  const eligible = new Date(now.getTime() + windowMs).toISOString();
  if (!(await moveAgreement(client, agreement, 'READY_FOR_RELEASE', { releaseEligibleAt: eligible, inspectionWindowSec: Math.round(windowMs / 1000), remindersSent: [] }, actor))) return { windowMs, releaseEligibleAt: null }; // a dispute beats proof of delivery
  // Svc-6: the customer gave their service code, so the work is done; the same check time follows.
  if (agreement.senderId) await createActivityRecord(client, agreement.senderId, opts.service ? 'PAYMENT' : 'DELIVERY',
    opts.service ? 'You gave your service code · the job is done' : 'Your parcel has arrived · check it, then release the money',
    `You have ${humanWindow(windowMs)} to report a problem. After that the money is released to the seller and can’t be reversed.`, agreement.id);
  return { windowMs, releaseEligibleAt: eligible };
}

/**
 * True when this deal's delivery was confirmed with the buyer's handover code: a rider (or the seller at a meetup)
 * typed it at the handover. A courier's own record, or the buyer's tap alone, does not count.
 */
export async function handoverCodeConfirmed(client: any, agreement: any): Promise<boolean> {
  if (!agreement?.activeShipmentId) return false;
  const { data: shipment } = await client.models.Shipment.get({ id: agreement.activeShipmentId });
  if (!shipment || !usesHandoverCode(kindOf(shipment))) return false;
  const events = await listAll<any>(nextToken => client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: shipment.id }, { nextToken }));
  return events.some((e: any) => e.type === 'CODE_CONFIRMED');
}

export { RULES };
