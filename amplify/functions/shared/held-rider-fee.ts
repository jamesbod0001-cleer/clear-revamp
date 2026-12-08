import { updateAgreementIf } from './conditional-update';
import { deliveryFeeOf } from './rules';
import { fail } from './auth.utils';

/**
 * A seller's own rider paid from delivery money the buyer already paid (owner, 8 Dec 2026).
 *
 * When the buyer paid for delivery with the item and no courier was booked with that money, the seller may send their
 * own rider and have the rider's fee come out of it, up to that amount. The seller pays nothing more, the rider is paid
 * by Cleer after delivery, and whatever is left of the delivery money goes back to the buyer when the deal releases.
 *
 * The rider's fee is still its own record (so the rider accepts it, adds a bank and is paid like any rider), but no
 * one pays into it. The money is the item deal's: it is set aside there when the rider collects the parcel
 * (deliveryFeeState QUOTED → BOOKED for the fee amount, tied to this fee by deliveryRiderFeeId), and the payout
 * checks the item deal's payment instead of one on the fee.
 */
export const HELD_DELIVERY = 'HELD_DELIVERY';
const kobo = (n: unknown) => Math.round(Number(n ?? 0) * 100);

export const paidFromHeld = (fee: any): boolean => !!fee && fee.serviceKind === 'RIDER_DELIVERY' && fee.riderFeeSource === HELD_DELIVERY;

/** Delivery money on a paid deal that no courier was booked with: the most a seller's own rider can be paid from it. */
export function heldForRider(parent: any): number {
  if (!parent || parent.currency !== 'NGN' || parent.deliveryFeeState !== 'QUOTED' || !['FUNDED', 'IN_PROGRESS'].includes(parent.status)) return 0;
  return deliveryFeeOf(parent);
}

/**
 * True when this deal's delivery money is set aside for exactly this fee. RETURNED counts too: once the item deal
 * releases, the part of the delivery money the rider did not need goes back to the buyer and the deal is marked so,
 * while the rider's part stays set aside (a rider may add their bank days later).
 */
export const heldClaimedFor = (parent: any, fee: any): boolean =>
  !!parent && !!fee && parent.deliveryRiderFeeId === fee.id && ['BOOKED', 'RETURNED'].includes(parent.deliveryFeeState) && kobo(parent.deliveryBookedPrice) === kobo(fee.amount);

/** The fee can go ahead: the rider accepted it and the item deal still holds (or has already set aside) its money. */
export function heldFeeBacked(parent: any, fee: any): boolean {
  if (!paidFromHeld(fee) || !parent || fee.deliveryParentAgreementId !== parent.id) return false;
  return heldClaimedFor(parent, fee) || kobo(heldForRider(parent)) >= kobo(fee.amount);
}

/**
 * Sets the money aside as the rider collects the parcel. Until then nothing is spent, so a deal cancelled before
 * pickup returns all the delivery money to the buyer. Safe to repeat. Refuses the pickup if the money is gone.
 */
export async function claimHeldDelivery(client: any, shipment: any): Promise<void> {
  if (!shipment?.riderFeeAgreementId) return;
  const fee = (await client.models.Agreement.get({ id: shipment.riderFeeAgreementId })).data;
  if (!paidFromHeld(fee)) return;
  const parent = (await client.models.Agreement.get({ id: shipment.agreementId })).data;
  if (!parent || fee.deliveryParentAgreementId !== parent.id || fee.deliveryShipmentId !== shipment.id) fail('RIDER_FEE_UNPAID');
  if (heldClaimedFor(parent, fee)) return;
  if (kobo(heldForRider(parent)) < kobo(fee.amount)) fail('RIDER_FEE_UNPAID', 'The delivery money for this rider is no longer held. Ask the seller to check the deal.');
  const ok = await updateAgreementIf(client, { id: parent.id, deliveryFeeState: 'BOOKED', deliveryBookedPrice: fee.amount, deliveryRiderFeeId: fee.id, lastUpdatedBy: 'RIDER_DELIVERY' },
    { deliveryFeeState: { eq: 'QUOTED' }, status: { eq: parent.status } });
  if (!ok) fail('CHANGED', 'This delivery changed. Refresh to see its current status.');
}

/** A fee that ended before the rider collected anything gives the money back to the deal, unspent. */
export async function releaseHeldDelivery(client: any, fee: any): Promise<void> {
  if (!paidFromHeld(fee) || !fee.deliveryParentAgreementId) return;
  await updateAgreementIf(client, { id: fee.deliveryParentAgreementId, deliveryFeeState: 'QUOTED', deliveryBookedPrice: null, deliveryRiderFeeId: null, lastUpdatedBy: 'RIDER_DELIVERY' },
    { deliveryRiderFeeId: { eq: fee.id }, deliveryFeeState: { eq: 'BOOKED' } });
}
