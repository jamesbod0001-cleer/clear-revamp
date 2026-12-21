import { fail } from './auth.utils';
import { createActivityRecord } from './activity.utils';
import { sealAddress, openAddress, dropoffArea } from './courier-quote';
import { updateAgreementIf } from './conditional-update';
import type { Addr } from './providers/courier-provider';

/**
 * The buyer changes the delivery address after paying and before a rider or courier is booked (CEO, 21 Dec 2026),
 * instead of asking the seller. Once, and in the same state as the first address: a move to another state changes
 * the whole delivery, so that stays with the seller (or a cancel).
 *
 * Nothing about money changes here. Every booking reads the address from the deal and refuses a price made for the old
 * one ("Get prices again"), so the seller simply prices the new address. If it costs more than the buyer paid for
 * delivery, the seller asks the buyer to top up (the existing top-up); anything left over goes back to the buyer.
 * A rider the seller has asked but who hasn't accepted yet (CREATED) sees the new address before accepting.
 */
export const paidAddressRow = (agreementId: string) => `${agreementId}:paidaddr`;
/** Before booking: no delivery, or a rider the seller asked who hasn't accepted yet. */
export const beforeBooking = (s: any) => !s || ['CANCELLED', 'FAILED', 'RETURNED'].includes(s.status) || (s.method === 'RIDER' && s.status === 'CREATED' && !s.riderAcceptedAt);

export async function paidAddressChanged(client: any, agreementId: string) {
  try { return (await client.models.HandoverCode.get({ id: paidAddressRow(agreementId) })).data?.hash === 'changed'; } catch { return false; }
}

export async function changeBeforeBooking(client: any, a: any, s: any, place: Addr, actor: string, codeKey: string) {
  if (!['FUNDED', 'IN_PROGRESS'].includes(a.status)) fail('TOO_LATE', 'The address can’t be changed on this order now.');
  if (!beforeBooking(s)) fail('USE_NEW_ADDRESS', 'Your delivery is already booked. Use “Change the delivery address” on the delivery.');
  if (!a.deliveryDropoff) fail('NO_ADDRESS', 'This order has no delivery address to change. Message the seller.');
  if (a.goodsDestination === 'shippedAbroad') fail('ABROAD', 'An address abroad is changed by the seller. Message them.');
  const first = openAddress(codeKey, a.deliveryDropoff);
  const area = dropoffArea(place);
  if (first && dropoffArea(first) !== area) fail('OTHER_STATE', `The new address must be in ${dropoffArea(first)}, like the first one. For another state, message the seller or cancel the order.`);
  if (await paidAddressChanged(client, a.id)) fail('ALREADY_CHANGED', 'You’ve already changed the address once since paying. Message the seller if it needs to change again.');
  // Claimed first, so two taps at once can't both change it.
  // A marker left by a change that didn't go through ('void') is taken over; a real change ('changed') is not.
  const claim = await client.models.HandoverCode.create({ id: paidAddressRow(a.id), hash: 'changed' }).catch(() => null);
  if (!claim?.data || claim.errors?.length) {
    const retaken = await client.graphql({ query: `mutation PaidAddressClaim($input: UpdateHandoverCodeInput!, $condition: ModelHandoverCodeConditionInput) { updateHandoverCode(input: $input, condition: $condition) { id } }`,
      variables: { input: { id: paidAddressRow(a.id), hash: 'changed' }, condition: { hash: { eq: 'void' } } } }).catch(() => null);
    if (!retaken || retaken.errors?.length) fail('ALREADY_CHANGED', 'You’ve already changed the address once since paying. Message the seller if it needs to change again.');
  }
  const ok = await updateAgreementIf(client, { id: a.id, deliveryDropoff: sealAddress(codeKey, place), deliveryDropoffArea: area, lastUpdatedBy: actor }, { status: { eq: a.status } });
  if (!ok) {
    await client.models.HandoverCode.update({ id: paidAddressRow(a.id), hash: 'void' }).catch(() => undefined);
    fail('CHANGED', 'The order has just changed. Refresh and try again.');
  }
  // A rider asked but not yet accepted: the job they see goes to the new address. Typed by the buyer for a rider they
  // ordered, it is the full address; on a seller's rider the street stays held on the deal and only the pin moves.
  if (s && s.method === 'RIDER' && s.status === 'CREATED') {
    const buyerOrdered = !!s.orderedById && s.orderedById === a.senderId;
    const pin = typeof place.lat === 'number' && typeof place.lng === 'number' ? { lat: place.lat, lng: place.lng } : {};
    const dropoff = buyerOrdered
      ? { name: place.name ?? area, address: [place.address, (place as any).landmark].filter(Boolean).join(' · ').slice(0, 300), state: place.state, ...pin }
      : s.dropoff ? { name: area, state: place.state, ...pin } : null;
    if (dropoff) await client.models.Shipment.update({ id: s.id, dropoff }).catch(() => undefined);
  }
  const text = a.deliveryChoice === 'SELF'
    ? `The buyer changed the delivery address, still in ${area}. You said you’d deliver it yourself: take it to the new address.`
    : s && s.method === 'RIDER' && s.status === 'CREATED'
      ? `The buyer changed the delivery address, still in ${area}. Your rider sees the new address before accepting.`
      : `The buyer changed the delivery address, still in ${area}. Get delivery prices again before you book. If it costs more than the buyer paid, ask them to top up; anything left over goes back to them.`;
  if (a.recipientId) await createActivityRecord(client, a.recipientId, 'DELIVERY', 'Delivery address changed', text, a.id).catch(() => undefined);
  return { area, km: null, extra: null, stage: 'beforeBooking' as const };
}
