import { randomUUID } from 'node:crypto';
import { updateAgreementIf } from './conditional-update';
import { fail } from './auth.utils';

/** Claim the active slot before any external booking. Ambiguous bookings remain reserved for review. */
export async function reserveDeliverySlot(client: any, a: any, actor: string) {
  const id = randomUUID();
  const previous = a.activeShipmentId;
  const condition = { status: { eq: a.status }, ...(previous ? { activeShipmentId: { eq: previous } } : { or: [{ activeShipmentId: { attributeExists: false } }, { activeShipmentId: { eq: null } }] }) };
  if (!await updateAgreementIf(client, { id: a.id, activeShipmentId: id, deliveryBookingState: 'PENDING', lastUpdatedBy: actor }, condition)) fail('CHANGED', 'A delivery booking is already being created. Refresh before trying again.');
  return id;
}
export async function bookingReview(client: any, a: any, shipmentId: string) {
  const held = await updateAgreementIf(client, { id:a.id, deliveryBookingState:'REVIEW', lastUpdatedBy:'DELIVERY_BOOKING' }, { activeShipmentId:{eq:shipmentId} });
  if (!held) fail('CHANGED');
  const id=`booking-${shipmentId}`;
  const r=await client.models.ExceptionCase.create({id,kind:'DELIVERY_ISSUE',severity:'HIGH',status:'OPEN',agreementId:a.id,
    summary:'Delivery booking outcome requires reconciliation. Do not book again until the provider confirms cancellation or completion.',suggestedAction:'Reconcile provider booking before clearing the active delivery slot.',createdAt:new Date().toISOString()});
  if(r.errors?.length && !(await client.models.ExceptionCase.get({id})).data) fail('BOOKING_REVIEW_SAVE_FAILED');
}
