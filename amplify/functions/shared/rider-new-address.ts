import { RULES } from './rules';
import { fail } from './auth.utils';
import { appendDeliveryEvent } from './proof-chain';
import { createActivityRecord } from './activity.utils';
import { sealAddress, openAddress, dropoffArea } from './courier-quote';
import type { Addr } from './providers/courier-provider';
import { attemptsFailed, shipmentEvents } from './rider-return';
import { currentExtra, extraState, extraFor, requestRiderExtra, riderKmFromBuyer } from './rider-extra';

/**
 * The buyer gives a new address after the rider couldn't deliver (CEO, 21 Dec 2026). While the rider is on the way
 * back and a try is left, the buyer can send the rider somewhere else. The rules for a second trip still hold: more
 * than RULES.deliveryReturns.freeRedeliveryKm from the rider, the buyer pays the extra first; the rider can always say
 * no and carry on back to the seller.
 */
export const NEW_ADDRESS_NOTE = 'Buyer gave a new address';

/**
 * Where the full new address is kept: sealed, in the HandoverCode table no app user can read (a field on Shipment
 * would grow the generated data types past what TypeScript can check). Only the rider's page opens it.
 */
export const newAddressRow = (shipmentId: string) => `${shipmentId}:newaddr`;

/** The buyer's new address, opened for the rider; null when there is none. */
export async function movedTo(client: any, s: any, codeKey: string): Promise<any> {
  if (!codeKey || !s?.id) return null;
  try {
    const { data } = await client.models.HandoverCode.get({ id: newAddressRow(s.id) });
    return data?.sealed ? openAddress(codeKey, data.sealed) : null;
  } catch { return null; }
}

type Ev = { type?: string | null; note?: string | null; lat?: number | null; lng?: number | null; occurredAt?: string | null };
const time = (e: Ev) => Date.parse(e.occurredAt ?? '') || 0;

/** The new address given since the last failed try, as the area and pin the rider may see (never the street). */
export function newAddressSince(events: Ev[]): { area: string | null; lat: number | null; lng: number | null } | null {
  const lastFail = Math.max(0, ...events.filter(e => e.type === 'NOT_DELIVERED').map(time));
  const given = events.filter(e => e.type === 'ADMIN_NOTE' && String(e.note ?? '').startsWith(NEW_ADDRESS_NOTE) && time(e) >= lastFail).sort((a, b) => time(a) - time(b)).at(-1);
  if (!given) return null;
  const area = String(given.note).slice(NEW_ADDRESS_NOTE.length).replace(/^[\s:·-]+/, '').trim() || null;
  return { area, lat: typeof given.lat === 'number' ? given.lat : null, lng: typeof given.lng === 'number' ? given.lng : null };
}

/**
 * Whether the new address costs an extra trip: further than the free distance from the rider's last shared location.
 * With no distance to go on (the address couldn't be found on the map, or the rider shared no location) the extra is
 * asked too, so a rider is never sent an unknown distance for nothing; it is refunded in full if they don't deliver.
 */
export function needsExtra(km: number | null): boolean {
  return km == null || km > RULES.deliveryReturns.freeRedeliveryKm;
}

export type NewAddressResult = { area: string; km: number | null; extra: number | null };

/**
 * Saves the buyer's new address: the full address sealed (only the rider sees it, on the next trip), and the pin in
 * the shipment's `dropoff` so distance, the door check and "rider is near" all follow the new place.
 */
export async function giveNewAddress(client: any, agreement: any, s: any, place: Addr, actor: string, codeKey: string,
  deps: { tell?: (phone: string, body: string) => Promise<unknown>; locate?: (address: string) => Promise<{ lat: number; lng: number } | null> } = {}): Promise<NewAddressResult> {
  if (s.status !== 'RETURNING') fail('NOT_RETURNING', 'You can give a new address only after the rider couldn’t deliver.');
  const events = await shipmentEvents(client, s.id);
  if (attemptsFailed(events) >= RULES.deliveryReturns.maxAttempts) fail('LAST_TRY', 'The rider has already tried twice, so the parcel goes back to the seller.');
  const fee = await currentExtra(client, s.id), state = extraState(fee);
  if (state === 'ENDED') fail('TOO_LATE', 'The time to pay for the extra trip has passed, so the parcel goes back to the seller.');

  const area = dropoffArea(place);
  const pinOf = (p: any) => (typeof p?.lat === 'number' && typeof p?.lng === 'number' ? { lat: p.lat, lng: p.lng } : null);
  // The app's address form has no map pin, so the address is looked up; a failed lookup just means no distance.
  const pin = pinOf(place) ?? (deps.locate && place.address ? await deps.locate(place.address).catch(() => null) : null);
  const km = pin ? riderKmFromBuyer(events, pin) : null;
  let extra: number | null = state === 'NONE' ? null : Number(fee?.amount ?? 0) || null;

  // Saved only while the parcel is still on its way back: a rider who has just handed it in isn't sent anywhere.
  const sealed = sealAddress(codeKey, place);
  const r = await client.graphql({ query: `mutation NewDropoff($input: UpdateShipmentInput!, $condition: ModelShipmentConditionInput) { updateShipment(input: $input, condition: $condition) { id } }`, variables: {
    input: { id: s.id, dropoff: { name: area, state: place.state ?? s.dropoff?.state ?? null, ...(pin ?? {}) } },
    condition: { status: { eq: 'RETURNING' } } } });
  if (r.errors?.length) fail('CHANGED', 'The delivery has just changed. Refresh and try again.');
  const row = { id: newAddressRow(s.id), hash: 'new-address', sealed };
  const saved = await client.models.HandoverCode.update(row).catch(() => null);
  if (!saved?.data) {
    const made = await client.models.HandoverCode.create(row);
    if (made.errors?.length || !made.data) fail('TRY_AGAIN', 'The address couldn’t be saved. Try again.');
  }
  await appendDeliveryEvent(client, s, { type: 'ADMIN_NOTE', source: 'BUYER_APP', actorId: actor, note: `${NEW_ADDRESS_NOTE} · ${area}`, ...(pin ?? {}) });

  if (state === 'NONE' && needsExtra(km)) {
    const riderFee = s.riderFeeAgreementId ? Number((await client.models.Agreement.get({ id: s.riderFeeAgreementId })).data?.amount ?? 0) : 0;
    const amount = extraFor(agreement, riderFee);
    if (amount >= 100) { await requestRiderExtra(client, agreement, s, amount); extra = amount; }
  }

  const money = extra ? `₦${extra.toLocaleString('en-NG')}` : null;
  const far = km != null ? `${km} km from you` : `in ${area}`;
  // The rider hears it at once, and chooses on their page: go to the new address, or carry on back to the seller.
  if (deps.tell && s.riderPhone) {
    await deps.tell(s.riderPhone, `Cleer: the buyer gave a new address ${far}. ${money ? `They pay ${money} extra first. ` : ''}Open your Cleer link to go there, or carry on back to the seller.`).catch(() => undefined);
  }
  await createActivityRecord(client, s.sellerId, 'DELIVERY', 'The buyer gave a new address',
    `The rider may take the parcel there (${area}) instead of bringing it back. You’ll be told either way.`, s.agreementId).catch(() => undefined);
  return { area, km, extra };
}
