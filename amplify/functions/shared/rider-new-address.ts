import { RULES } from './rules';
import { fail } from './auth.utils';
import { appendDeliveryEvent } from './proof-chain';
import { createActivityRecord } from './activity.utils';
import { sealAddress, openAddress, dropoffArea } from './courier-quote';
import type { Addr } from './providers/courier-provider';
import { attemptsFailed, shipmentEvents } from './rider-return';
import { currentExtra, extraState, extraFor, requestRiderExtra, riderKmFromBuyer, riderMoveId, riderExtraId, endRiderExtra } from './rider-extra';
import { kmBetween } from './rider-web';
import { getMessaging } from './providers/messaging-provider';
import { riderText } from './rider-texts';

/**
 * The buyer changes where the parcel goes (CEO, 21 Dec 2026), in the app or on WhatsApp.
 * - Before the first try (the rider has the job and hasn't failed yet): once per delivery. Within
 *   RULES.deliveryReturns.freeRedeliveryKm of the first address it applies at once. Further, or distance unknown, the
 *   buyer pays the extra first (its own record, `ride-extra-move-`); until then the rider keeps to the first address.
 *   The rider can always say no: the parcel then goes to the first address and any extra paid comes back in full.
 * - After the rider couldn't deliver (on the way back, a try left): measured from the rider; the second trip's extra.
 *   The rider can always say no and carry on back to the seller.
 */
export const NEW_ADDRESS_NOTE = 'Buyer gave a new address';

/**
 * Where the full new address is kept: sealed, in the HandoverCode table no app user can read (a field on Shipment
 * would grow the generated data types past what TypeScript can check). Only the rider's page opens it.
 */
export const newAddressRow = (shipmentId: string) => `${shipmentId}:newaddr`;

/** The address the parcel was going to before the first change, so a rider who says no can go there instead. */
export const oldAddressRow = (shipmentId: string) => `${shipmentId}:oldaddr`;

/** Row states: a new address after a failed try; one changed before the first try; one waiting for its extra; refused by the rider; the extra not paid. */
const IN_USE = ['new-address', 'moved'];
/** Where the rider may be when the buyer changes the address before the first try. */
export const BEFORE_FIRST_TRY = ['BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY'];
export const MOVE_ASKED_NOTE = 'Buyer asked to change the address, paying the extra first';
export const MOVE_DECLINED_NOTE = 'Rider can’t go to the new address: delivering to the first one';

const pinOf = (p: any) => (typeof p?.lat === 'number' && typeof p?.lng === 'number' ? { lat: p.lat, lng: p.lng } : null);
/** Only the fields the shipment's Place has: anything else would be refused by the data API. */
const asPlace = (p: any, area?: string) => {
  const out: any = { name: area ?? p?.name ?? '' };
  for (const k of ['address', 'state', 'lat', 'lng', 'kind']) if (p?.[k] != null && !(area && k === 'address')) out[k] = p[k];
  return out;
};

/** The rider's text for a changed address: the street, who to give it to and their number, and how to say no. */
function riderMoveText(s: any, key: 'moved' | 'movePaid', place: any, km: number | null) {
  return riderText(s.riderLang, key, { ref: s.riderRef ?? '', km: km != null ? ` (${km} km from the first)` : '', who: firstName(place?.contactName ?? place?.name) ?? 'the buyer',
    address: place?.address ? `, ${[place.address, place.landmark].filter(Boolean).join(' · ').slice(0, 110)}` : '', call: place?.phone ? ` Call ${place.phone}` : '' });
}
const firstName = (v: unknown) => typeof v === 'string' && v.trim() ? v.trim().split(/\s+/)[0] : null;
/** Whether the buyer has changed the address before the first try and the rider hasn't answered it yet: step 9 applies. */
export async function moveOpen(client: any, shipmentId: string) {
  const row = await rowOf(client, newAddressRow(shipmentId));
  return !!row && ['moved', 'pending'].includes(row.hash);
}

async function rowOf(client: any, id: string) {
  try { return (await client.models.HandoverCode.get({ id })).data ?? null; } catch { return null; }
}
async function saveRow(client: any, row: { id: string; hash: string; sealed?: string }) {
  const saved = await client.models.HandoverCode.update(row).catch(() => null);
  if (saved?.data) return;
  const made = await client.models.HandoverCode.create(row);
  if (made.errors?.length || !made.data) fail('TRY_AGAIN', 'The address couldn’t be saved. Try again.');
}
async function setDropoff(client: any, s: any, dropoff: any) {
  const r = await client.graphql({ query: `mutation NewDropoff($input: UpdateShipmentInput!, $condition: ModelShipmentConditionInput) { updateShipment(input: $input, condition: $condition) { id } }`, variables: {
    input: { id: s.id, dropoff }, condition: { status: { eq: s.status } } } });
  if (r.errors?.length) fail('CHANGED', 'The delivery has just changed. Refresh and try again.');
}

/**
 * The buyer's new address, opened for the rider; null when there is none. A change waiting for its extra is applied
 * here once the buyer has paid (and dropped once the time to pay has passed), so every reader sees the same address.
 */
export async function movedTo(client: any, s: any, codeKey: string): Promise<any> {
  if (!codeKey || !s?.id) return null;
  const row = await rowOf(client, newAddressRow(s.id));
  if (!row?.sealed) return null;
  const place = openAddress(codeKey, row.sealed);
  if (IN_USE.includes(row.hash)) return place;
  if (row.hash !== 'pending' || !BEFORE_FIRST_TRY.includes(s.status)) return null;
  const state = extraState(await currentExtra(client, s.id, riderMoveId(s.id)).catch(() => null));
  if (state === 'ENDED') { await saveRow(client, { id: row.id, hash: 'lapsed' }).catch(() => undefined); return null; }
  if (state !== 'PAID' || !place) return null;
  try { await setDropoff(client, s, asPlace(place, dropoffArea(place))); } catch { return null; }
  await saveRow(client, { id: row.id, hash: 'moved' }).catch(() => undefined);
  await appendDeliveryEvent(client, s, { type: 'ADMIN_NOTE', source: 'SYSTEM', note: `${NEW_ADDRESS_NOTE} · ${dropoffArea(place)}`, ...(pinOf(place) ?? {}) }).catch(() => undefined);
  await createActivityRecord(client, s.buyerId, 'DELIVERY', 'Your rider is going to your new address', `${s.riderName ?? 'Your rider'} has the new address.`, s.agreementId).catch(() => undefined);
  // Every rider is texted the new street, whether they use the page, WhatsApp, SMS or USSD.
  // Best effort: getMessaging() itself throws when messaging isn't set up (mock in live mode), so both are caught.
  if (s.riderPhone) { try { await getMessaging().sendSms(s.riderPhone, riderMoveText(s, 'movePaid', place, null)); } catch { /* the rider's page and chat show it */ } }
  return place;
}

/** A change made before the first try, as the rider's page shows it: applied, or waiting for the buyer to pay. */
export async function addressChange(client: any, s: any, codeKey: string) {
  if (!BEFORE_FIRST_TRY.includes(s.status)) return null;
  const moved = await movedTo(client, s, codeKey);
  const row = await rowOf(client, newAddressRow(s.id));
  if (!row || !['moved', 'pending'].includes(row.hash)) return null;
  const place = moved ?? (row.sealed ? openAddress(codeKey, row.sealed) : null);
  const old = await rowOf(client, oldAddressRow(s.id));
  const before = old?.hash === 'old-address' && old.sealed ? openAddress(codeKey, old.sealed) : null;
  const fee = row.hash === 'pending' ? await currentExtra(client, s.id, riderMoveId(s.id)).catch(() => null) : null;
  return { state: row.hash === 'moved' ? 'MOVED' : 'PENDING', area: place ? dropoffArea(place) : null, km: kmBetween(pinOf(before), pinOf(place)), extra: fee ? Number(fee.amount) : null };
}

/** The rider says no to a change made before the first try: the parcel goes to the first address; any extra comes back. */
export async function declineMove(client: any, s: any, codeKey: string, actor: string, source = 'RIDER_WEB') {
  if (!BEFORE_FIRST_TRY.includes(s.status)) fail('NOT_ACTIVE');
  const row = await rowOf(client, newAddressRow(s.id));
  if (!row || !['moved', 'pending'].includes(row.hash)) fail('NO_CHANGE', 'The buyer hasn’t changed the address.');
  if (row.hash === 'moved') {
    const old = await rowOf(client, oldAddressRow(s.id));
    const before = old?.hash === 'old-address' && old.sealed ? openAddress(codeKey, old.sealed) : null;
    await setDropoff(client, s, before ? asPlace(before) : null);
  }
  await saveRow(client, { id: row.id, hash: 'declined' });
  await endRiderExtra(client, s.id, actor, 'move').catch(() => undefined);
  await appendDeliveryEvent(client, s, { type: 'ADMIN_NOTE', source, actorId: actor, note: MOVE_DECLINED_NOTE });
  await createActivityRecord(client, s.buyerId, 'DELIVERY', 'Your rider can’t go to the new address',
    `${s.riderName ?? 'Your rider'} is bringing it to the first address. Call them if you need to meet somewhere else.${row.hash === 'pending' ? ' Nothing extra is taken.' : ''}`, s.agreementId).catch(() => undefined);
  return { ok: true, message: 'Noted. Deliver to the first address.' };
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

export type NewAddressResult = { area: string; km: number | null; extra: number | null; pending?: boolean; extraId?: string | null };
type Deps = { tell?: (phone: string, body: string) => Promise<unknown>; locate?: (address: string) => Promise<{ lat: number; lng: number } | null> };

/**
 * Saves the buyer's new address: the full address sealed (only the rider sees it, on the next trip), and the pin in
 * the shipment's `dropoff` so distance, the door check and "rider is near" all follow the new place.
 */
export async function giveNewAddress(client: any, agreement: any, s: any, place: Addr, actor: string, codeKey: string,
  deps: Deps = {}): Promise<NewAddressResult> {
  const events = await shipmentEvents(client, s.id);
  if (BEFORE_FIRST_TRY.includes(s.status) && attemptsFailed(events) === 0) return changeBeforeTry(client, agreement, s, place, actor, codeKey, deps);
  if (s.status !== 'RETURNING') fail('TOO_LATE', 'The address can’t be changed now. Call your rider.');
  if (attemptsFailed(events) >= RULES.deliveryReturns.maxAttempts) fail('LAST_TRY', 'The rider has already tried twice, so the parcel goes back to the seller.');
  const fee = await currentExtra(client, s.id), state = extraState(fee);
  if (state === 'ENDED') fail('TOO_LATE', 'The time to pay for the extra trip has passed, so the parcel goes back to the seller.');

  const area = dropoffArea(place);
  // The app's address form has no map pin, so the address is looked up; a failed lookup just means no distance.
  const pin = pinOf(place) ?? (deps.locate && place.address ? await deps.locate(place.address).catch(() => null) : null);
  const km = pin ? riderKmFromBuyer(events, pin) : null;
  let extra: number | null = state === 'NONE' ? null : Number(fee?.amount ?? 0) || null;

  // Saved only while the parcel is still on its way back: a rider who has just handed it in isn't sent anywhere.
  await setDropoff(client, { ...s, status: 'RETURNING' }, asPlace({ ...place, ...(pin ?? {}) }, area));
  await saveRow(client, { id: newAddressRow(s.id), hash: 'new-address', sealed: sealAddress(codeKey, { ...place, ...(pin ?? {}) } as Addr) });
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
  return { area, km, extra, extraId: extra ? riderExtraId(s.id) : null };
}

/**
 * Before the first try: once per delivery. Measured from the first address (the rider's job was priced to it). Near:
 * applied at once. Far, or no distance known: the buyer pays the extra first and the rider keeps to the first address
 * until then (applied in movedTo).
 */
async function changeBeforeTry(client: any, agreement: any, s: any, place: Addr, actor: string, codeKey: string, deps: Deps): Promise<NewAddressResult> {
  const prev = await rowOf(client, newAddressRow(s.id));
  if (prev && ['moved', 'pending'].includes(prev.hash)) fail('ALREADY_CHANGED', 'You’ve already changed the address once. Call your rider if it needs to change again.');
  if (prev?.hash === 'declined') fail('RIDER_SAID_NO', 'Your rider couldn’t take the new address. Call them to agree where to meet.');
  const area = dropoffArea(place);
  // The first address: the buyer's own on a job the seller ordered (held by Cleer), else what was typed for the rider.
  const sellerOrdered = !!s.orderedById && s.orderedById === s.sellerId;
  const first: any = (sellerOrdered && codeKey ? openAddress(codeKey, agreement.deliveryDropoff) : null) ?? s.dropoff ?? null;
  const locate = async (p: any) => pinOf(p) ?? (deps.locate && p?.address ? await deps.locate(p.address).catch(() => null) : null);
  const pin = await locate(place), firstPin = pinOf(s.dropoff) ?? await locate(first);
  const km = kmBetween(firstPin, pin);
  // Kept once, so a rider who says no is sent back to exactly where the job was going.
  if (!(await rowOf(client, oldAddressRow(s.id)))) {
    await saveRow(client, s.dropoff ? { id: oldAddressRow(s.id), hash: 'old-address', sealed: sealAddress(codeKey, asPlace(s.dropoff) as Addr) } : { id: oldAddressRow(s.id), hash: 'old-none' });
  }
  const full = { ...place, ...(pin ?? {}) } as Addr;
  let amount = 0;
  if (needsExtra(km)) {
    // A rider the seller pays directly has no Cleer fee to add an extra to: that change is agreed by phone.
    if (!s.riderUserId) fail('CALL_RIDER', 'The new address is far from the first one, so agree it with your rider by phone.');
    const riderFee = s.riderFeeAgreementId ? Number((await client.models.Agreement.get({ id: s.riderFeeAgreementId })).data?.amount ?? 0) : 0;
    amount = extraFor(agreement, riderFee);
  }
  const far = amount >= 100;
  if (far) {
    await requestRiderExtra(client, agreement, s, amount, true);
    await saveRow(client, { id: newAddressRow(s.id), hash: 'pending', sealed: sealAddress(codeKey, full) });
    await appendDeliveryEvent(client, s, { type: 'ADMIN_NOTE', source: 'BUYER_APP', actorId: actor, note: `${MOVE_ASKED_NOTE} · ${area}` });
  } else {
    await setDropoff(client, s, asPlace(full, area));
    await saveRow(client, { id: newAddressRow(s.id), hash: 'moved', sealed: sealAddress(codeKey, full) });
    await appendDeliveryEvent(client, s, { type: 'ADMIN_NOTE', source: 'BUYER_APP', actorId: actor, note: `${NEW_ADDRESS_NOTE} · ${area}`, ...(pin ?? {}) });
  }
  // One text for every rider (page, WhatsApp, SMS or USSD): the new street when it applies, or that it waits for payment.
  if (deps.tell && s.riderPhone) {
    await deps.tell(s.riderPhone, far
      ? riderText(s.riderLang, 'moveWait', { ref: s.riderRef ?? '', km: km != null ? ` (${km} km from the first)` : '', fee: `₦${amount.toLocaleString('en-NG')}` })
      : riderMoveText(s, 'moved', full, km)).catch(() => undefined);
  }
  await createActivityRecord(client, s.sellerId, 'DELIVERY', 'The buyer changed the delivery address',
    far ? `They asked for ${area}, paying the rider an extra first. Nothing changes for you.` : `The rider is told to take it to ${area} instead. Nothing changes for you.`, s.agreementId).catch(() => undefined);
  return { area, km, extra: far ? amount : null, pending: far, extraId: far ? riderMoveId(s.id) : null };
}
