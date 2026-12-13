import { randomUUID } from 'node:crypto';
import { updateAgreementIf } from './conditional-update';
import { fail } from './auth.utils';

/** Claim the active slot before any external booking. Ambiguous bookings remain reserved for review. */
/**
 * Claim the active slot before any external booking. `payer` records, in the same write, which money pays the courier
 * (the buyer's delivery fee, their extra payment, the seller's payment), so a booking can never exist without a payer.
 * Ambiguous bookings remain reserved, and paid for, until staff review them.
 */
export async function reserveDeliverySlot(client: any, a: any, actor: string, payer: Record<string, unknown> = {}) {
  if (['PENDING', 'REVIEW'].includes(a.deliveryBookingState)) {
    fail('BOOKING_PENDING', 'Cleer is checking the previous delivery booking. Do not book again.');
  }
  const id = randomUUID();
  const previous = a.activeShipmentId;
  const condition = { status: { eq: a.status }, ...(previous ? { activeShipmentId: { eq: previous } } : { or: [{ activeShipmentId: { attributeExists: false } }, { activeShipmentId: { eq: null } }] }) };
  if (!await updateAgreementIf(client, { id: a.id, activeShipmentId: id, deliveryBookingState: 'PENDING', deliveryBookingStartedAt: new Date().toISOString(), lastUpdatedBy: actor, ...payer }, condition)) fail('CHANGED', 'A delivery booking is already being created. Refresh before trying again.');
  return id;
}
export async function bookingReview(client: any, a: any, shipmentId: string, provider?: string, providerRef?: string) {
  const held = await updateAgreementIf(client, { id:a.id, deliveryBookingState:'REVIEW', lastUpdatedBy:'DELIVERY_BOOKING' }, { activeShipmentId:{eq:shipmentId}, deliveryBookingState:{ne:'COMPLETE'} });
  if (!held) fail('CHANGED');
  const id=`booking-${shipmentId}`;
  const r=await client.models.ExceptionCase.create({id,kind:'DELIVERY_BOOKING',severity:'HIGH',status:'OPEN',agreementId:a.id,
    summary:'Delivery booking outcome requires reconciliation. Do not book again until the provider confirms cancellation or completion.',suggestedAction:provider
      ? `Check ${provider} for agreement ${a.id}${providerRef ? ` and booking reference ${providerRef}` : ''}. Confirm the existing booking or its cancellation before clearing the slot.`
      : 'Reconcile provider booking before clearing the active delivery slot.',createdAt:new Date().toISOString()});
  if(r.errors?.length && !(await client.models.ExceptionCase.get({id})).data) fail('BOOKING_REVIEW_SAVE_FAILED');
}

/** A courier clearly refused the booking, so nothing was booked: give the deal its delivery slot back. */
export async function releaseDeliverySlot(client: any, a: any, shipmentId: string, actor: string, unpay: Record<string, unknown> = {}) {
  await updateAgreementIf(client, { id: a.id, activeShipmentId: a.activeShipmentId ?? null, deliveryBookingState: null, lastUpdatedBy: actor, ...unpay }, { activeShipmentId: { eq: shipmentId } });
}

/**
 * A booking that never finished (the function stopped between reserving the slot and recording the courier's answer)
 * would otherwise block the deal silently. After this long it goes to staff like any unclear booking.
 */
export const STUCK_BOOKING_MS = 30 * 60_000;
export async function reviewStuckBookings(client: any, agreements: any[]) {
  const cutoff = Date.now() - STUCK_BOOKING_MS;
  for (const a of agreements) {
    if (a.deliveryBookingState !== 'PENDING' || !a.activeShipmentId) continue;
    const started = Date.parse(a.deliveryBookingStartedAt ?? a.updatedAt ?? '');
    if (!Number.isFinite(started) || started > cutoff) continue;
    const shipment = await client.models.Shipment.get({ id: a.activeShipmentId });
    if (shipment.errors?.length) continue;
    await bookingReview(client, a, a.activeShipmentId, shipment.data?.provider, shipment.data?.providerRef).catch(() => undefined);
  }
}

/** The courier account Cleer books from has run out of money. Nothing is booked on credit; staff are told once a day. */
export async function courierWalletLow(client: any, provider: string, agreementId?: string) {
  const id = `courier-wallet-${provider}-${new Date().toISOString().slice(0, 10)}`;
  await client.models.ExceptionCase.create({ id, kind: 'COURIER_WALLET_LOW', severity: 'HIGH', status: 'OPEN', ...(agreementId && agreementId !== 'none' ? { agreementId } : {}),
    summary: `The ${provider} courier account has no money left, so bookings with it are being refused.`, suggestedAction: `Top up the ${provider} account. Sellers are being told to choose another courier meanwhile.`, createdAt: new Date().toISOString() }).catch(() => undefined);
}

/** Whether a courier's account was found empty today and staff have not marked it topped up (the case is still open). */
export async function walletLowToday(client: any, provider: string) {
  const r = await client.models.ExceptionCase.get({ id: `courier-wallet-${provider}-${new Date().toISOString().slice(0, 10)}` }).catch(() => null);
  return r?.data?.status === 'OPEN';
}
