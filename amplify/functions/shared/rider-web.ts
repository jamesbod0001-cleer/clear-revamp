import { randomBytes, randomInt } from 'node:crypto';
import { currentExtra, extraState, riderKmFromBuyer } from './rider-extra';
import { newAddressSince, movedTo, addressChange, declineMove } from './rider-new-address';
import { sha256, appendDeliveryEvent, hashHandoverCode } from './proof-chain';
import { createActivityRecord } from './activity.utils';
import { fail } from './auth.utils';
import { bookFundedRiderShipment, acceptRiderFeeOnly, needsRiderBank, BANK_OPEN } from './rider-payments';
import { renewRiderLink } from './rider-link';
import { riderPayeeAction, type RiderVerificationDeps } from './rider-payee';
import { checkAtDoor } from './door-check';
import { riderMinutesAway, riderNearNotice } from './rider-near';
import { openAddress } from './courier-quote';
import { sealCode, openCode } from './handover-code';
import { RULES } from './rules';
import { moveRiderShipment } from './rider-state';
import { RIDER_AT_SELLER_NOTE, atDoorSince, atSellerSince, attemptsFailed, parcelBack } from './rider-return';

/** A location the page sent, or null. */
function validLocation(input: any): { lat: number; lng: number } | null {
  const { lat, lng } = input ?? {};
  return typeof lat === 'number' && typeof lng === 'number' && Number.isFinite(lat) && Number.isFinite(lng) && Math.abs(lat) <= 90 && Math.abs(lng) <= 180 ? { lat, lng } : null;
}

export type RiderPayeeDeps = RiderVerificationDeps & { banks(): Promise<{ code: string; name: string }[]> };
const PAYABLE = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'];

const MESSAGES: Record<string, string> = {
  RIDER_FEE_UNPAID: 'Wait: your delivery fee hasn’t been paid yet. Don’t pick up.',
  RIDER_VERIFICATION_REQUIRED: 'We could not confirm this payout account belongs to you.',
  BANK_NAME_MISMATCH: 'The bank account name does not match your verified name. Use an account in your own name.',
  BANK_ALREADY_LINKED: 'That bank account is linked to another Cleer profile.',
  INVALID_BANK: 'Choose your bank and enter your 10-digit account number.',
  FEE_ACCEPTANCE_REQUIRED: 'Tick the box to accept the fee.',
  PAYEE_LOCKED: 'This fee can no longer be changed.',
  TOO_MANY_ATTEMPTS: 'Too many verification attempts. Ask the requester to contact Cleer support.',
  PAYMENTS_UNAVAILABLE: 'Rider payments are not available right now.',
  LINK_EXPIRED: 'This link has expired. Ask the requester to share a new one.',
  NOT_ACTIVE: 'Updates for this delivery are closed.',
  INVALID_LINK: 'This link is not complete. Open the full link from your SMS or WhatsApp message.',
  INVALID_STEP: 'This step is not available right now. Check the current step on this page and try again.',
  NOTE_REQUIRED: 'Describe the problem in a few words.',
  REASON_REQUIRED: 'Choose why you couldn’t deliver.',
  INVALID_LOCATION: 'Your location could not be read. Try sharing it again.',
  TRY_AGAIN: 'That did not go through. Try again.',
  UNKNOWN_ACTION: 'That did not go through. Refresh the page and try again.',
  NO_RIDER_PAYMENT: 'There is no fee to accept on this delivery.',
  ACCOUNT_RESTRICTED: 'This Cleer profile cannot receive payments right now. Contact Cleer support.',
  IDENTITY_UNAVAILABLE: 'Identity verification is unavailable. Your fee has not been accepted. Try again later.',
  IDENTITY_LINK_REQUIRED: 'We could not confirm your identity with that number. Check it and try again.',
  VERIFICATION_SAVE_FAILED: 'We could not save your verification. Try again.',
  BANK_SAVE_FAILED: 'We could not save your bank account. Try again.',
  BANK_UNAVAILABLE: 'Bank verification is unavailable. Try again later.',
  FEE_LOCKED: 'This fee can no longer be changed.',
  CHANGED: 'This delivery just changed. Check the page and try again.',
  LOOKUP_FAILED: 'We could not load this delivery. Try again.',
};
const FALLBACK_MESSAGE = 'Something went wrong. Try again.';

/** The sentence shown on the rider page for a refused action. Never a bare error code. */
export function riderMessage(e: any): string {
  const [code, text] = String(e?.message ?? '').split('|');
  if (MESSAGES[code]) return MESSAGES[code];
  return text && text !== code && !/^[A-Z0-9_]+$/.test(text) ? text : FALLBACK_MESSAGE;
}

/** What the rider may see about their own fee: never the requester's identity or the item price. */
async function riderPayment(client: any, s: any) {
  if (!s.riderFeeAgreementId) return null;
  const fee = (await client.models.Agreement.get({ id: s.riderFeeAgreementId })).data;
  if (!fee || fee.deliveryShipmentId !== s.id || fee.recipientId !== s.riderUserId) return null;
  const rider = s.riderUserId ? (await client.models.User.get({ id: s.riderUserId })).data : null;
  return { amount: fee.amount, currency: fee.currency ?? 'NGN', status: fee.status, accepted: !!fee.acceptedAt,
    needsIdentity: !rider || !['NIN', 'BUSINESS'].includes(rider.kycTier),
    // ID and bank are asked once the job is done (or the fee is earned), never before pickup.
    needsBank: needsRiderBank(fee) && BANK_OPEN.includes(fee.status),
    bankDue: needsRiderBank(fee) && BANK_OPEN.includes(fee.status) && (['DELIVERED', 'CONFIRMED', 'RETURNED'].includes(s.status) || fee.status === 'READY_FOR_RELEASE'),
    bankLast4: fee.acceptedAt && /^\d{10}$/.test(fee.recipientAccountNumber ?? '') ? fee.recipientAccountNumber.slice(-4) : null,
    // The bank's own name for the account the fee goes to ("Opay •••• 3321"), from the rider's verified payout account.
    bankName: fee.acceptedAt && /^\d{10}$/.test(fee.recipientAccountNumber ?? '') ? await bankNameOf(client, fee) : null };
}
async function bankNameOf(client: any, fee: any) {
  try { return (await client.models.PayoutDestination.get({ accountNumber: fee.recipientAccountNumber, bankCode: fee.recipientBankCode })).data?.bankName ?? null; } catch { return null; }
}
/** Straight-line distance in km between two pins, to one decimal; null when either pin is missing. */
export function kmBetween(a: any, b: any): number | null {
  const ok = (p: any) => p && typeof p.lat === 'number' && typeof p.lng === 'number' && Number.isFinite(p.lat) && Number.isFinite(p.lng) && Math.abs(p.lat) <= 90 && Math.abs(p.lng) <= 180;
  if (!ok(a) || !ok(b)) return null;
  const r = (d: number) => d * Math.PI / 180, dLat = r(b.lat - a.lat), dLng = r(b.lng - a.lng);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(r(a.lat)) * Math.cos(r(b.lat)) * Math.sin(dLng / 2) ** 2;
  return Math.round(12742 * Math.asin(Math.min(1, Math.sqrt(h))) * 10) / 10;
}

/** The HandoverCode row that keeps the seller's pickup code sealed, so it can be shown to the seller again. */
const pickupRow = (shipmentId: string) => `${shipmentId}:pickup`;

/**
 * Writes a new 4-digit pickup code: its hash on the shipment (what the rider's code is checked against) and the code
 * sealed in a row no app user can read (what the seller's delivery screen shows). `expect` is the hash it replaces,
 * or null for the first one; a request that lost the race to another writes nothing.
 */
/** A new code in place of the current one (the return code): the rider who typed the pickup code doesn't know it. */
export const replacePickupCode = (client: any, s: any, codeKey: string) => writePickupCode(client, s, codeKey, s.pickupCodeHash ?? null);

async function writePickupCode(client: any, s: any, codeKey: string, expect: string | null) {
  const code = String(randomInt(0, 10000)).padStart(4, '0');
  const hash = hashHandoverCode(code, codeKey);
  const condition = expect ? { pickupCodeHash: { eq: expect } } : { or: [{ pickupCodeHash: { attributeExists: false } }, { pickupCodeHash: { attributeType: '_null' } }] };
  const r = await client.graphql({ query: `mutation RiderPickupCode($input: UpdateShipmentInput!, $condition: ModelShipmentConditionInput) { updateShipment(input: $input, condition: $condition) { id } }`, variables: {
    input: { id: s.id, pickupCodeHash: hash }, condition,
  } });
  if (r.errors?.length || !r.data?.updateShipment) return null; // another request wrote one first
  // A new code starts with a clean count of wrong tries.
  const row = { id: pickupRow(s.id), hash, sealed: sealCode(codeKey, code), attempts: 0, lockedUntil: null };
  const created = await client.models.HandoverCode.create(row);
  if (created.errors?.length || !created.data) await client.models.HandoverCode.update(row);
  return code;
}

/**
 * Creates the seller's 4-digit pickup code once. The seller (or their shop staff) sees it on the delivery screen and
 * shows it to the rider, who types it to confirm pickup. The buyer never sees it, and it is never sent as a hash.
 */
export async function ensurePickupCode(client: any, s: any, codeKey: string) {
  if (!await writePickupCode(client, s, codeKey, null)) return;
  await createActivityRecord(client, s.sellerId, 'DELIVERY', 'Rider pickup code', 'Open the delivery in Cleer, or reply PICKUP in the Cleer WhatsApp chat, to see your 4-digit pickup code. Show it to the rider when they collect the item.', s.agreementId);
}

/**
 * The seller's pickup code, to show on their delivery screen while the rider has not collected yet. A job from before
 * codes were kept sealed gets a new code (the old one was only hashed and can't be shown again).
 */
export async function pickupCodeFor(client: any, s: any, codeKey: string): Promise<string | null> {
  if (!codeKey) return null;
  if (!s.pickupCodeHash) {
    const made = await writePickupCode(client, s, codeKey, null);
    if (made) return made;
    s = (await client.models.Shipment.get({ id: s.id })).data ?? s;
  }
  const { data: row } = await client.models.HandoverCode.get({ id: pickupRow(s.id) });
  const code = row && row.hash === s.pickupCodeHash ? openCode(codeKey, row.sealed) : null;
  if (code) return code;
  return writePickupCode(client, s, codeKey, s.pickupCodeHash);
}

export async function riderWebAction(client: any, input: any, apply: (s: any, op: string, arg: string, source: string) => Promise<string>, payee?: RiderPayeeDeps, codeKey = ''): Promise<any> {
  if (!/^[A-Za-z0-9_-]{43}$/.test(input.riderToken ?? '')) fail('INVALID_LINK');
  const access = await client.models.RiderAccess.get({ id: sha256(input.riderToken) });
  const link = access.data;
  if (access.errors?.length || !link || !Number.isFinite(Date.parse(link.expiresAt)) || Date.parse(link.expiresAt) <= Date.now()) fail('LINK_EXPIRED');
  await renewRiderLink(client, link);
  return riderLinkAction(client, link, input, apply, payee, codeKey, 'RIDER_WEB');
}

/** Actions a rider can take in WhatsApp chat. Location, ID and bank stay on the secure web page. */
export const RIDER_CHAT_ACTIONS = ['get', 'accept', 'decline', 'acceptFee', 'arrived', 'pickup', 'atGate', 'delivered', 'couldntDeliver', 'resume', 'returned', 'problem', 'noNewAddress'];

/**
 * One rider action on one job, once the rider is known: by the link's secret (the web page) or by the WhatsApp number
 * the seller assigned (the chat, source RIDER_WHATSAPP). `link` is the RiderAccess row, or `{ phone, shipmentId }` in chat.
 */
export async function riderLinkAction(client: any, link: any, input: any, apply: (s: any, op: string, arg: string, source: string) => Promise<string>, payee: RiderPayeeDeps | undefined, codeKey: string, source: 'RIDER_WEB' | 'RIDER_WHATSAPP'): Promise<any> {
  if (source === 'RIDER_WHATSAPP' && !RIDER_CHAT_ACTIONS.includes(input.action)) fail('UNKNOWN_ACTION');
  const { data: stored } = await client.models.Shipment.get({ id: link.shipmentId });
  if (!stored || stored.method !== 'RIDER' || stored.riderPhone !== link.phone) fail('LINK_EXPIRED');
  const { data: agreement } = await client.models.Agreement.get({ id: stored.agreementId });
  // A job that was replaced by another delivery is closed, except that its rider can still add the bank an earned fee goes to.
  const replaced = !agreement || agreement.activeShipmentId !== stored.id;
  if (replaced && !(agreement && stored.riderFeeAgreementId && ['get', 'banks', 'payee', 'bankName'].includes(input.action))) fail('NOT_ACTIVE');
  const s = PAYABLE.includes(agreement.status) ? await bookFundedRiderShipment(client, stored) : stored;
  const canAct = !replaced && ['BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY', 'ISSUE', 'RETURNING'].includes(s.status) && PAYABLE.includes(agreement.status);
  if (input.action === 'get') {
    // The seller's pickup code is normally made when the rider is assigned; an older job gets one on first open.
    if (s.status === 'BOOKED' && !s.pickupCodeHash) await ensurePickupCode(client, s, codeKey);
    const current = s.status === 'BOOKED' ? (await client.models.Shipment.get({ id: s.id })).data ?? s : s;
    const accepted = !!current.riderAcceptedAt, arrived = !!current.riderArrivedPickupAt;
    // Four steps, one at a time: the new job, at pickup, on the way to the buyer, at the buyer's door.
    const onTheWay = ['PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY'].includes(s.status);
    const step = s.status === 'BOOKED' || s.status === 'CREATED' ? (accepted ? 1 : 0) : onTheWay ? 2 : s.status === 'RETURNING' ? 2 : 3;
    const events = onTheWay || s.status === 'RETURNING' ? await eventsOf(client, s.id) : [];
    const atDoor = events.some((e: any) => e.type === 'AT_DOOR');
    const pickup = await pickupForRider(client, agreement, s);
    // A change the buyer made before the first try (applied once paid, inside addressChange/movedTo).
    const move = canAct && (onTheWay || s.status === 'BOOKED') ? await addressChange(client, s, codeKey).catch(() => null) : null;
    const moved = s.status === 'RETURNING' || onTheWay ? await movedTo(client, s, codeKey) : null;
    return { ref: s.riderRef, status: s.status, agreementStatus: agreement.status, canAct: canAct && !current.riderDeclinedAt, declined: !!current.riderDeclinedAt,
      canPass: !replaced && ['BOOKED', 'CREATED'].includes(s.status) && PAYABLE.includes(agreement.status) && !current.riderAcceptedAt && !current.riderDeclinedAt && !(await riderPayment(client, s))?.accepted,
      payment: await riderPayment(client, s),
      accepted, arrived, step, atDoor, done: ['DELIVERED', 'CONFIRMED', 'RETURNED'].includes(s.status),
      // The waits on a failed delivery (RULES.deliveryReturns): the door countdown, attempts left, the wait at the seller's.
      atDoorAt: (() => { const v = atDoorSince(events); return v ? new Date(v).toISOString() : null; })(),
      atSellerAt: (() => { const v = atSellerSince(events); return v ? new Date(v).toISOString() : null; })(),
      attemptsLeft: Math.max(0, RULES.deliveryReturns.maxAttempts - attemptsFailed(events)),
      doorWaitMs: RULES.deliveryReturns.doorWaitMs, returnCodeWaitMs: RULES.deliveryReturns.returnCodeWaitMs,
      // The extra for a second trip, if the buyer was asked for one (rider-extra.ts).
      extra: s.status === 'RETURNING' ? await currentExtra(client, s.id).then(f => f ? { amount: f.amount, state: extraState(f) } : null).catch(() => null) : null,
      // A new address from the buyer since the last try: only the area and how far it is from the rider, until they go.
      move,
      newAddress: s.status === 'RETURNING' ? (() => { const n = newAddressSince(events); return n ? { area: n.area, km: n.lat != null ? riderKmFromBuyer(events, n) : null } : null; })() : null,
      item: shortItem(agreement.description),
      // Who the rider deals with. The seller handed over the job, so the rider calls them at pickup; the buyer's name,
      // address and phone come only once the parcel is on its way (and never on a job the buyer ordered, where the
      // buyer's own address was typed for the rider).
      pickup,
      // How far the parcel goes, pin to pin, so the rider can judge the fee before taking the job. Only a number: no street.
      dropKm: kmBetween(pickup, dropPin(agreement, s, codeKey, moved)),
      buyer: onTheWay || s.status === 'RETURNING' ? await buyerForRider(client, agreement, s, codeKey) : null,
      // Before pickup the rider only learns the area the parcel is going to, never the street: enough to decide.
      dropArea: onTheWay ? null : dropAreaForRider(agreement, s, codeKey, moved) };
  }
  // The rider can't go to the address the buyer changed to before the first try: back to the first one (rider-new-address.ts).
  if (input.action === 'noNewAddress') {
    if (!canAct) fail('NOT_ACTIVE');
    return declineMove(client, s, codeKey, `RIDER:${s.riderPhone}`, source);
  }
  // Back at the seller's with the parcel: recorded with the rider's location, and the seller is told to give the code.
  if (input.action === 'atSeller') {
    if (!canAct || s.status !== 'RETURNING') fail('NOT_ACTIVE');
    const loc = validLocation(input);
    if (atSellerSince(await eventsOf(client, s.id)) == null) {
      await appendDeliveryEvent(client, s, { type: 'ADMIN_NOTE', source, actorId: `RIDER:${s.riderPhone}`, note: RIDER_AT_SELLER_NOTE, ...(loc ?? {}) });
      await createActivityRecord(client, s.sellerId, 'DELIVERY', 'Your rider is back with the parcel', 'Check the parcel, then show the rider the return code in Cleer.', s.agreementId).catch(() => undefined);
    }
    const wait = Math.round(RULES.deliveryReturns.returnCodeWaitMs / 60_000);
    return { ok: true, message: `The seller has been told you are here. If they don’t give you the code within ${wait} minutes, you can confirm the return with your location.` };
  }
  // The seller isn't there or won't give the code: after the wait, the rider's location at the seller's address confirms
  // the return (CEO, 21 Dec 2026). The seller can still report a problem; staff see the case.
  if (input.action === 'noSellerReturn') {
    if (!canAct || s.status !== 'RETURNING') fail('NOT_ACTIVE');
    const since = atSellerSince(await eventsOf(client, s.id));
    if (since == null) fail('INVALID_STEP', 'Tap “I’m at the seller” first.');
    const left = since + RULES.deliveryReturns.returnCodeWaitMs - Date.now();
    if (left > 0) fail('TOO_SOON', `Wait ${Math.ceil(left / 60_000)} more minutes for the seller.`);
    const loc = validLocation(input);
    if (!loc) fail('LOCATION_REQUIRED', 'Turn on location so Cleer can see you are at the seller’s address.');
    const pin = await pickupForRider(client, agreement, s);
    const km = kmBetween(loc, pin);
    if (km != null && km * 1000 > RULES.deliveryReturns.returnNearM) fail('NOT_AT_SELLER', 'You don’t seem to be at the seller’s address. Go there first.');
    await moveRiderShipment(client, s, 'RETURNED', { issueOpenAt: s.issueOpenAt ?? new Date().toISOString() });
    await parcelBack(client, s, agreement, `RIDER:${s.riderPhone}`, source);
    await appendDeliveryEvent(client, s, { type: 'ADMIN_NOTE', source, actorId: `RIDER:${s.riderPhone}`, note: 'Return confirmed by the rider’s location: the seller gave no code', ...loc });
    await createActivityRecord(client, s.sellerId, 'DELIVERY', 'Return confirmed without your code', 'Your rider waited at your address and confirmed the return with their location. If you don’t have the parcel, report a problem in Cleer within 24 hours.', s.agreementId).catch(() => undefined);
    await client.models.ExceptionCase.create({ kind: 'RETURN_REVIEW', severity: 'LOW', status: 'OPEN', agreementId: s.agreementId, userId: s.sellerId,
      summary: 'Return confirmed by the rider’s location; the seller gave no return code', suggestedAction: 'Only if the seller reports that the parcel is not with them: check the rider’s location record and call both.', createdAt: new Date().toISOString() } as any).catch(() => undefined);
    return { ok: true, message: 'Return confirmed. Thank you.' };
  }
  // The rider types the seller's return code (shared/rider-return.ts). Without one the seller confirms in the app.
  if (input.action === 'returned') {
    if (!canAct || s.status !== 'RETURNING') fail('NOT_ACTIVE');
    return { ok: true, message: await apply(s, '8', String(input.code ?? '').replace(/\D/g, '').slice(0, 4), source) };
  }
  if (input.action === 'atGate' || input.action === 'couldntDeliver' || input.action === 'resume') {
    if (!canAct) fail('NOT_ACTIVE');
    const op = input.action === 'atGate' ? '5' : input.action === 'couldntDeliver' ? '6' : '7';
    if (op === '6' && !['UNREACHABLE', 'REFUSED', 'WRONG_ADDRESS', 'ITEM_PROBLEM'].includes(String(input.reason ?? ''))) fail('REASON_REQUIRED');
    return { ok: true, message: await apply(s, op, String(input.reason ?? ''), source) };
  }
  // Prototype "Accept job" and "I've arrived at pickup". Both only apply to a booked job, and each records a timestamp once.
  if (s.riderDeclinedAt && input.action !== 'get') fail('NOT_ACTIVE');
  if (input.action === 'accept') {
    if (s.status !== 'BOOKED') fail('INVALID_STEP');
    if (!s.riderAcceptedAt) {
      await client.models.Shipment.update({ id: s.id, riderAcceptedAt: new Date().toISOString() });
      await appendDeliveryEvent(client, s, { type: 'RIDER_ACCEPTED', source, actorId: `RIDER:${s.riderPhone}` });
    }
    return { ok: true, message: 'Job accepted. Head to pickup.' };
  }
  // "Not for me": a rider who hasn't accepted can pass the job on. The seller is told to choose another rider, and this
  // rider's link stops working. No money has moved: the fee is only paid in after a rider accepts.
  if (input.action === 'decline') {
    if (!['BOOKED', 'CREATED'].includes(s.status) || s.riderAcceptedAt || s.riderDeclinedAt) fail('INVALID_STEP');
    // Once the fee is accepted the requester may already be paying it in, so the job can only be handed back by Cleer.
    const fee = s.riderFeeAgreementId ? (await client.models.Agreement.get({ id: s.riderFeeAgreementId })).data : null;
    if (fee?.acceptedAt) fail('INVALID_STEP');
    await passRiderJob(client, s, link, source);
    return { ok: true, closed: true, message: 'Job passed on. Thank you.' };
  }
  if (input.action === 'arrived') {
    if (s.status !== 'BOOKED' || !s.riderAcceptedAt) fail('INVALID_STEP');
    if (!s.riderArrivedPickupAt) {
      await client.models.Shipment.update({ id: s.id, riderArrivedPickupAt: new Date().toISOString() });
      await appendDeliveryEvent(client, s, { type: 'RIDER_AT_PICKUP', source, actorId: `RIDER:${s.riderPhone}` });
      await createActivityRecord(client, s.sellerId, 'DELIVERY', 'Rider arrived for pickup', 'Your rider is here. Open the delivery in Cleer and show them your 4-digit pickup code: they type it on their phone to confirm pickup.', s.agreementId);
    }
    return { ok: true, message: 'Seller has been told you have arrived.' };
  }
  if (input.action === 'acceptFee') {
    // One tap: no ID or bank before pickup. They are asked after delivery, before the fee is paid out.
    if (!PAYABLE.includes(agreement.status)) fail('NOT_ACTIVE');
    if (!s.riderFeeAgreementId) fail('NO_RIDER_PAYMENT');
    const fee = await acceptRiderFeeOnly(client, s);
    // One button in the design: accepting the fee is accepting the job.
    if (!s.riderAcceptedAt) {
      await client.models.Shipment.update({ id: s.id, riderAcceptedAt: new Date().toISOString() });
      await appendDeliveryEvent(client, s, { type: 'RIDER_ACCEPTED', source, actorId: `RIDER:${s.riderPhone}` });
    }
    // Paid in already (from money Cleer holds): the timeline says so now. A fee still to be paid in is marked when it
    // is, in bookFundedRiderShipment.
    if (fee.status === 'FUNDED') {
      if (s.status === 'CREATED') await bookFundedRiderShipment(client, s);
      else await appendDeliveryEvent(client, s, { type: 'RIDER_FEE_SECURED', source: 'SYSTEM', note: 'Held safely until the parcel is delivered' });
    }
    return { ok: true, message: fee.status === 'AWAITING_FUNDING' ? 'Fee accepted. Waiting for it to be paid. Don’t pick up yet.' : 'Job accepted. Your fee is secured. Head to pickup.' };
  }
  if (input.action === 'banks' || input.action === 'payee' || input.action === 'bankName') {
    if (!payee) fail('PAYMENTS_UNAVAILABLE');
    // After delivery the item deal may already be closed; the rider can still add the bank their earned fee goes to.
    const fee = s.riderFeeAgreementId ? (await client.models.Agreement.get({ id: s.riderFeeAgreementId })).data : null;
    if (!PAYABLE.includes(agreement.status) && !(fee && needsRiderBank(fee) && BANK_OPEN.includes(fee.status))) fail('NOT_ACTIVE');
    if (input.action === 'banks') return { banks: await payee.banks() };
    if (input.action === 'bankName') return { accountName: await riderBankName(link, input, payee!, fee) };
    return riderPayeeAction(client, link, s, input, payee);
  }
  if (!canAct) fail(s.status === 'CREATED' && s.riderFeeAgreementId ? 'RIDER_FEE_UNPAID' : 'NOT_ACTIVE');
  if (input.action === 'location') {
    const { lat, lng, accuracyM } = input;
    if (typeof lat !== 'number' || typeof lng !== 'number' || !Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180 || (accuracyM != null && (typeof accuracyM !== 'number' || !Number.isFinite(accuracyM) || accuracyM < 0 || accuracyM > 5000))) fail('INVALID_LOCATION');
    if (link.lastLocationAt && Date.now() - Date.parse(link.lastLocationAt) < 10_000) return { ok: true, message: 'Location already up to date.' };
    const at = new Date().toISOString();
    const claim = await client.graphql({ query: `mutation RiderLocation($input: UpdateRiderAccessInput!, $condition: ModelRiderAccessConditionInput) { updateRiderAccess(input: $input, condition: $condition) { id } }`, variables: {
      input: { id: link.id, lastLocationAt: at }, condition: link.lastLocationAt ? { lastLocationAt: { eq: link.lastLocationAt } } : { lastLocationAt: { attributeExists: false } },
    } });
    if (claim.errors?.length) fail('TRY_AGAIN');
    await appendDeliveryEvent(client, s, { type: 'LOCATION', source: 'RIDER_WEB', actorId: `RIDER:${link.phone}`, lat, lng, accuracyM, occurredAt: at });
    const minutes = s.buyerId ? riderMinutesAway(s.status, s.dropoff, { lat, lng, accuracyM }) : null;
    if (minutes) {
      const n = riderNearNotice(s.riderName, minutes);
      // A fixed id: the buyer hears it once per delivery, however often the location comes in.
      await createActivityRecord(client, s.buyerId, 'DELIVERY', n.heading, n.text, s.agreementId, undefined, undefined, `rider-near-${s.id}`).catch(() => undefined);
    }
    return { ok: true, message: 'Location shared.' };
  }
  const op = ({ pickup: '1', onway: '2', delivered: '3', problem: '4' } as Record<string, string>)[input.action];
  if (!op) fail('UNKNOWN_ACTION');
  if (op === '1' && s.status !== 'BOOKED') fail('INVALID_STEP');
  if (op === '2' && !['PICKED_UP', 'IN_TRANSIT'].includes(s.status)) fail('INVALID_STEP');
  if (op === '3' && !['PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY'].includes(s.status)) fail('INVALID_STEP');
  // Pickup needs the accept and arrival steps first, then the seller's 4-digit code. The code is checked in apply().
  if (op === '1' && (!s.riderAcceptedAt || !s.riderArrivedPickupAt)) fail('INVALID_STEP');
  const arg = String(op === '3' || op === '1' ? input.code ?? '' : input.note ?? '').trim().slice(0, 500);
  if (op === '3' && !/^\d{6}$/.test(arg)) fail('CODE_REQUIRED', 'Enter the buyer’s 6-digit code.');
  if (op === '1' && !/^\d{4}$/.test(arg)) fail('CODE_REQUIRED', 'Enter the seller’s 4-digit pickup code.');
  // The code only counts at the door. A rider with no recent location (or an address with no coordinates) is not blocked.
  if (op === '3' && checkAtDoor(s.dropoff, { lat: s.lastLat, lng: s.lastLng, at: s.lastLocationAt }) === 'TOO_FAR') {
    fail('NOT_AT_DESTINATION', 'You do not seem to be at the delivery address yet. Share your location again at the door, then enter the code.');
  }
  if (op === '4' && arg.length < 5) fail('NOTE_REQUIRED');
  return { ok: true, message: await apply(s, op, arg, source) };
}

/**
 * The rider passes on a job they haven't accepted. Recorded once (riderDeclinedAt), with a delivery event, a note to the
 * seller and the rider's link closed, so the next rider the seller picks starts clean.
 */
export async function passRiderJob(client: any, s: any, link: any, source: string) {
  const at = new Date().toISOString();
  const r = await client.graphql({ query: `mutation RiderPassJob($input: UpdateShipmentInput!, $condition: ModelShipmentConditionInput) { updateShipment(input: $input, condition: $condition) { id } }`, variables: {
    input: { id: s.id, riderDeclinedAt: at },
    condition: { and: [{ or: [{ status: { eq: 'BOOKED' } }, { status: { eq: 'CREATED' } }] }, { riderPhone: { eq: s.riderPhone } }, { or: [{ riderAcceptedAt: { attributeExists: false } }, { riderAcceptedAt: { attributeType: '_null' } }] }] },
  } });
  if (r.errors?.length || !r.data?.updateShipment) fail('CHANGED');
  await appendDeliveryEvent(client, s, { type: 'ISSUE', source, actorId: `RIDER:${s.riderPhone}`, note: 'Rider passed on the job', occurredAt: at });
  await createActivityRecord(client, s.sellerId, 'DELIVERY', 'Your rider passed on this job', `${s.riderName ?? 'The rider'} said it’s not for them. Open the delivery in Cleer and choose another rider. No money has moved.`, s.agreementId);
  if (link?.id && link.expiresAt) await client.models.RiderAccess.update({ id: link.id, expiresAt: at }).catch(() => undefined);
}

/** The name on a bank account, shown to the rider to check before it is saved. Only while their fee still needs a bank. */
async function riderBankName(link: any, input: any, payee: RiderPayeeDeps, fee: any) {
  if (!fee || !needsRiderBank(fee) || !BANK_OPEN.includes(fee.status)) fail('PAYEE_LOCKED');
  const accountNumber = String(input.accountNumber ?? ''), bankCode = String(input.bankCode ?? '');
  if (!/^\d{10}$/.test(accountNumber) || !/^\d{3,8}$/.test(bankCode)) fail('INVALID_BANK');
  if ((link.verificationAttempts ?? 0) >= 3) fail('TOO_MANY_ATTEMPTS');
  try { return await payee.bankName(accountNumber, bankCode); } catch { fail('BANK_UNAVAILABLE'); }
}

const firstName = (n: unknown) => String(n ?? '').trim().split(/\s+/)[0] || null;
const shortItem = (d: unknown) => { const t = String(d ?? '').trim(); return t ? (t.length > 40 ? `${t.slice(0, 39)}…` : t) : null; };
async function eventsOf(client: any, shipmentId: string) {
  try { return (await client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId }, { limit: 200 })).data ?? []; } catch { return []; }
}
/** A map pin for the rider's Google Maps button, when the place has one. More exact than an address in most of Nigeria. */
function pin(p: any) {
  const ok = (v: any, lim: number) => typeof v === 'number' && Number.isFinite(v) && Math.abs(v) <= lim;
  return p && ok(p.lat, 90) && ok(p.lng, 180) ? { lat: p.lat, lng: p.lng } : {};
}
/** Where and from whom the rider collects: the seller's first name and phone, and the pickup address if one is known. */
async function pickupForRider(client: any, agreement: any, s: any) {
  let saved: any = null;
  try { saved = typeof agreement.deliveryPickup === 'string' ? JSON.parse(agreement.deliveryPickup) : agreement.deliveryPickup; } catch { saved = null; }
  const seller = s.sellerId ? (await client.models.User.get({ id: s.sellerId })).data : null;
  return { name: firstName(seller?.firstName ?? s.pickup?.name ?? saved?.name), phone: saved?.phone ?? s.pickup?.phone ?? seller?.phoneNumber ?? null,
    address: [s.pickup?.address ?? saved?.address, saved?.landmark].filter(Boolean).join(' · ') || null, ...pin(s.pickup?.address ? s.pickup : saved) };
}
/**
 * The buyer as the rider needs them at the door: first name, address with landmark, phone. On a job the seller
 * ordered, the address is the buyer's own (held by Cleer and opened only here); on one the buyer ordered, it is what
 * the buyer typed for the rider.
 */
export async function buyerForRider(client: any, agreement: any, s: any, codeKey: string) {
  const sellerOrdered = !!s.orderedById && s.orderedById === s.sellerId;
  const held: any = (await movedTo(client, s, codeKey)) ?? (sellerOrdered && codeKey ? openAddress(codeKey, agreement.deliveryDropoff) : null);
  const place: any = held ?? s.dropoff ?? null;
  // An address the seller typed for the rider carries no name or phone of its own (its name is the address), so the
  // buyer's first name and number come from their account. Never blank: with no address at all the rider is still
  // told who to hand it to and can call them.
  let account: any = null;
  if (sellerOrdered && !held?.phone && s.buyerId) {
    try { account = (await client.models.User.get({ id: s.buyerId })).data; } catch { account = null; }
  }
  const typedName = place?.name && place.name !== place.address ? place.name : null;
  return { name: firstName(held?.contactName ?? held?.name ?? account?.firstName ?? typedName), address: place ? ([place.address, place.landmark].filter(Boolean).join(' · ') || null) : null,
    phone: place?.phone ?? account?.phoneNumber ?? null, altPhone: place?.altPhone ?? null, ...pin(place) };
}
/** The area a parcel is going to (town and state, never the street), for a rider deciding whether to take the job. */
// `moved`: the new address the buyer gave after a failed try (rider-new-address.ts), when there is one: it wins.
function dropPin(agreement: any, s: any, codeKey: string, moved: any = null) {
  const sellerOrdered = !!s.orderedById && s.orderedById === s.sellerId;
  const held: any = moved ?? (sellerOrdered && codeKey ? openAddress(codeKey, agreement.deliveryDropoff) : null);
  return pin(held ?? s.dropoff ?? null);
}
function dropAreaForRider(agreement: any, s: any, codeKey: string, moved: any = null): string | null {
  const sellerOrdered = !!s.orderedById && s.orderedById === s.sellerId;
  const held: any = moved ?? (sellerOrdered && codeKey ? openAddress(codeKey, agreement.deliveryDropoff) : null);
  const place: any = held ?? s.dropoff ?? null;
  if (!place) return null;
  return [...new Set([place.city, place.state].map((v: any) => typeof v === 'string' ? v.trim() : '').filter(Boolean))].join(', ') || null;
}

export function riderWebPage() {
  const nonce = randomBytes(16).toString('base64');
  return { statusCode: 200, headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer',
    'Content-Security-Policy': `default-src 'none'; script-src 'nonce-${nonce}'; style-src 'nonce-${nonce}'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'` },
    body: `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Cleer delivery</title><style nonce="${nonce}">
*{box-sizing:border-box}html{-webkit-text-size-adjust:100%}[hidden]{display:none!important}
body{margin:0;font:16px/1.4 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,system-ui,sans-serif;color:#1C211C;background:#F6F7F9}
.bar{position:sticky;top:0;z-index:5;display:flex;align-items:center;gap:10px;padding:10px 16px;background:#fff;border-bottom:1px solid #E6E8EB}
.logo{display:flex;align-items:center;gap:7px;font-weight:700;font-size:18px;color:#030551;letter-spacing:-.01em}.logo i{width:28px;height:28px;border-radius:8px;background:#030551;display:flex;align-items:center;justify-content:center}.logo svg{width:17px;height:17px;fill:#60E491}
.ref{flex:1;min-width:0;display:flex;align-items:center;justify-content:center;gap:4px;font-size:12px;color:#575C57;white-space:nowrap;overflow:hidden}.ref svg{width:12px;height:12px;fill:#3B935C;flex:none}#status{overflow:hidden;text-overflow:ellipsis}
.langs{display:flex;gap:6px;overflow-x:auto;padding:8px 16px;background:#fff;border-bottom:1px solid #E6E8EB}.langs button{flex:none;min-height:34px;padding:0 12px;border-radius:17px;border:1px solid #D5D9DF;background:#fff;font:inherit;font-size:13px;font-weight:600;color:#030551;cursor:pointer}.langs button.on{background:#030551;border-color:#030551;color:#fff}
.tip{margin:10px 0 0;font-size:12px;line-height:1.45;color:#575C57}.ok{margin:10px 0 0;padding:10px 12px;border-radius:12px;background:#EEFDF3;color:#005833;font-size:14px;font-weight:600}
.loc{display:flex;align-items:center;gap:12px;margin-top:14px;padding:12px;border-radius:12px;border:1px solid #E6E8EB}.loc div{flex:1}.loc b{display:block;font-size:14px}.loc p{margin:2px 0 0;font-size:12px;color:#6D716D}
.sw{flex:none;width:48px;height:28px;border-radius:14px;border:0;background:#CCCDCC;position:relative;cursor:pointer}.sw:after{content:'';position:absolute;top:3px;left:3px;width:22px;height:22px;border-radius:11px;background:#fff;transition:left .15s}.sw.on{background:#3B935C}.sw.on:after{left:23px}
.why{display:flex;flex-direction:column;gap:6px;margin-top:12px}.why label{display:flex;align-items:center;gap:10px;min-height:46px;padding:0 12px;border-radius:12px;border:1px solid #D5D9DF;font-size:15px}.why input{width:20px;height:20px;accent-color:#030551}.why .other{display:block;min-height:0;padding:10px 12px}.why .other input{display:block;width:100%;height:44px;margin-top:6px;border-radius:10px;border:1px solid #D5D9DF;padding:0 10px;font:inherit;font-size:14px;accent-color:auto}
main{max-width:480px;margin:0 auto;padding:14px 16px 32px;display:flex;flex-direction:column;gap:12px}
#offline{margin:0;background:#FFF4DB;border:1px solid #EBDBC7;color:#563105;border-radius:12px;padding:10px 12px;font-size:13px}
#message{margin:0;background:#EBF1FC;color:#1D3B75;border-radius:12px;padding:10px 12px;font-size:13px;font-weight:600}#message:empty{display:none}
.stephd{display:flex;justify-content:space-between;align-items:center}.stepline{font-size:11px;font-weight:700;letter-spacing:.05em;text-transform:uppercase;color:#6D716D}
.helpl{display:flex;align-items:center;gap:4px;border:0;background:none;padding:4px 0;font:inherit;font-size:13px;font-weight:600;color:#365287;cursor:pointer}.helpl svg{width:16px;height:16px;fill:#365287}
.steps{display:grid;grid-template-columns:repeat(5,1fr);gap:4px;margin-top:6px}.steps div{display:flex;flex-direction:column;gap:4px}.steps i{display:block;height:4px;border-radius:4px;background:#E2E3E4}.steps span{font-size:10px;font-weight:600;color:#9B9E9B;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.steps .on i{background:#3B935C}.steps .now i{background:#365287}.steps .on span,.steps .now span{color:#1C211C}
.card{background:#fff;border:1px solid #E6E8EB;border-radius:16px;padding:16px;box-shadow:0 1px 2px rgba(3,5,81,.04)}
.nav{border-radius:16px;overflow:hidden;border:1px solid #E2E3E4;background:#fff;box-shadow:0 1px 2px rgba(3,5,81,.04)}
.navb{padding:12px 14px 14px;display:flex;flex-direction:column;gap:10px}.navb b{display:block;font-size:15px}.navb p{margin:3px 0 0;font-size:13px;line-height:1.4;color:#575C57}
.navrow{display:flex;gap:8px}.gmaps{flex:1;min-height:48px;border-radius:12px;background:#1A73E8;color:#fff;display:flex;align-items:center;justify-content:center;gap:8px;font-size:15px;font-weight:600;text-decoration:none}.gmaps svg{width:18px;height:18px;fill:#fff}
.call{min-height:48px;border-radius:12px;background:#EBF1FC;color:#030551;display:flex;align-items:center;justify-content:center;gap:8px;font-size:15px;font-weight:600;text-decoration:none}.call svg{width:19px;height:19px;fill:#030551}.call.sq{width:48px;flex:none}.call.wide{flex:1}.call.sq span{display:none}
.note{font-size:11px;color:#848784}
.tag{display:inline-flex;align-items:center;height:24px;padding:0 10px;border-radius:12px;font-size:11px;font-weight:700;letter-spacing:.02em;background:#EBF1FC;color:#1D3B75}
h1{font-size:22px;line-height:1.2;letter-spacing:-.01em;margin:10px 0 6px}.lead{font-size:14px;line-height:1.5;color:#575C57;margin:0}
.table{border-radius:14px;border:1px solid #E6E8EB;overflow:hidden;margin-top:14px}.jr{display:flex;justify-content:space-between;gap:14px;padding:10px 12px}.jr+.jr{border-top:1px solid #F0F1F3}.jr span{font-size:13px;color:#6D716D;flex:none}.jr b{font-size:13px;font-weight:600;text-align:right}
#callContact{margin-top:14px}
.codeL{display:block;margin:16px 0 -6px;font-weight:700;font-size:15px;color:#1C211C}#tag{display:none}.code{display:block;width:100%;height:64px;margin:14px 0 0;border-radius:12px;background:#fff;border:2px solid #8799BB;outline:none;text-align:center;font:600 28px ui-monospace,SFMono-Regular,Menlo,monospace;letter-spacing:.4em;color:#1C211C}.code:focus{border-color:#030551}.code::placeholder{color:#C2CBDE}
.btn{display:flex;align-items:center;justify-content:center;width:100%;min-height:54px;margin-top:14px;padding:0 14px;border:0;border-radius:12px;font:inherit;font-size:16px;font-weight:600;background:#60E491;color:#04190C;cursor:pointer;text-align:center}.btn:disabled{background:#CCCDCC;color:#848784}
h2{font-size:17px;margin:0 0 6px}
.sec{display:flex;align-items:center;justify-content:center;width:100%;min-height:48px;margin-top:10px;border-radius:12px;border:1px solid #C2CBDE;background:#fff;color:#030551;font:inherit;font-size:15px;font-weight:600;text-decoration:none;cursor:pointer}
.acct{margin:10px 0 0;padding:10px 12px;border-radius:12px;background:#EEFDF3;color:#005833;font-size:14px;font-weight:600}
.pay p{font-size:14px;line-height:1.5;margin:4px 0;color:#424742}.pay label{display:block;font-size:12px;font-weight:600;color:#6D716D;margin:12px 0 4px}.pay input,.pay select{display:block;width:100%;height:48px;border-radius:12px;border:1px solid #D5D9DF;background:#fff;padding:0 12px;font:inherit;font-size:15px;color:#1C211C}.pay input[type=file]{position:absolute;width:1px;height:1px;opacity:0}#selfieL{display:flex;align-items:center;gap:10px;min-height:52px;margin-top:12px;padding:0 14px;border:1.5px dashed #8799BB;border-radius:12px;background:#F6F7F9;color:#030551;font-size:14px;font-weight:600;cursor:pointer}#selfieL::before{content:'📷';font-size:20px}
.pay .check{display:flex;gap:10px;align-items:flex-start;margin-top:14px;font-size:14px;font-weight:500;color:#1C211C}.pay .check input{width:20px;height:20px;flex:none;margin:1px 0 0;accent-color:#030551}
.hr{display:flex;align-items:center;gap:12px;width:100%;min-height:54px;padding:0 2px;border:0;border-top:1px solid #F0F1F3;background:none;font:inherit;font-size:15px;color:#1C211C;text-decoration:none;text-align:left;cursor:pointer}.hr svg{width:20px;height:20px;fill:#365287;flex:none}.hr span{flex:1}.hr .chev{width:16px;height:16px;fill:none;stroke:#9B9E9B}#notDelivered svg{fill:#9F1B1D}#notDelivered{color:#9F1B1D;font-weight:600}
.chips{display:flex;flex-wrap:wrap;gap:6px;padding:2px 0 12px}.chips button{min-height:40px;padding:0 14px;border-radius:20px;border:1px solid #D5D9DF;background:#fff;font:inherit;font-size:13px;font-weight:600;color:#030551;cursor:pointer}
.prob{display:flex;gap:8px;padding-top:12px;border-top:1px solid #F0F1F3}.prob input{flex:1;min-width:0;height:46px;border-radius:12px;border:1px solid #D5D9DF;padding:0 12px;font:inherit;font-size:14px}.prob button{height:46px;padding:0 14px;border-radius:12px;border:1px solid #C2CBDE;background:#fff;color:#030551;font:inherit;font-size:14px;font-weight:600;cursor:pointer}
.intro .ic{font-size:30px;letter-spacing:.1em}.intro p{font-size:14px;line-height:1.5;color:#424742;margin:6px 0}
.foot{margin:4px 0 0;text-align:center;font-size:12px;line-height:1.5;color:#848784}
#lock{background:#fff;color:#1C211C;text-align:center}
</style></head><body>
<div class="bar"><span class="logo"><i><svg viewBox="0 0 24 24"><path d="M12 2 4 5v6c0 5 3.4 9.6 8 11 4.6-1.4 8-6 8-11V5zm-1.2 14.2-3.9-3.9 1.4-1.4 2.5 2.5 5-5 1.4 1.4z"/></svg></i>Cleer delivery</span><span class="ref"><svg viewBox="0 0 24 24"><path d="M17 9h-1V7a4 4 0 0 0-8 0v2H7a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-9a2 2 0 0 0-2-2zm-7-2a2 2 0 0 1 4 0v2h-4z"/></svg><span id="status" role="status">…</span></span><button class="helpl" id="helpLink" type="button" hidden><svg viewBox="0 0 24 24"><path d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20zm6.9 6h-3a5 5 0 0 0-1.9-1.9v-3A8 8 0 0 1 18.9 8zM12 15a3 3 0 1 1 0-6 3 3 0 0 1 0 6zM10 3.1v3A5 5 0 0 0 8.1 8h-3A8 8 0 0 1 10 3.1zM5.1 16h3a5 5 0 0 0 1.9 1.9v3A8 8 0 0 1 5.1 16zm8.9 4.9v-3a5 5 0 0 0 1.9-1.9h3a8 8 0 0 1-4.9 4.9z"/></svg><span id="helpLinkT"></span></button></div>
<div class="langs" id="langs" role="group" aria-label="Language"><button id="langen" type="button" lang="en">English</button><button id="langpcm" type="button" lang="pcm">Pidgin</button><button id="langyo" type="button" lang="yo">Yorùbá</button><button id="langha" type="button" lang="ha">Hausa</button><button id="langig" type="button" lang="ig">Igbo</button></div>
<main>
<p id="offline" hidden></p><p id="message" role="status" aria-live="polite"></p>
<section class="card intro" id="intro" hidden><div class="ic">📦 → 🛵 → ✅</div><h2 id="introTitle"></h2><p class="lead" id="introSub"></p><p id="intro1"></p><p id="intro2"></p><p id="intro3"></p><p class="tip" id="introSafe"></p><button class="btn" id="introOk" type="button"></button></section>
<section class="card" id="lock" hidden><p id="clock"></p><p id="lockStep"></p></section>
<div id="stepBox" hidden><div class="stephd"><span class="stepline" id="stepLine"></span></div><div class="steps" id="steps"></div></div>
<div class="nav" id="whoBox" hidden><div class="navb"><div><b id="whoName"></b><p id="whoAddr"></p></div><div class="navrow"><a class="gmaps" id="maps" target="_blank" rel="noopener"><svg viewBox="0 0 24 24"><path d="M21 3 3 10.5v1l7 2.5 2.5 7h1z"/></svg><span id="mapsT"></span></a><a class="call sq" id="callWho" aria-label="Call"><svg viewBox="0 0 24 24"><path d="M6.6 10.8a15.1 15.1 0 0 0 6.6 6.6l2.2-2.2a1 1 0 0 1 1-.25 11.4 11.4 0 0 0 3.6.57 1 1 0 0 1 1 1V20a1 1 0 0 1-1 1A17 17 0 0 1 3 4a1 1 0 0 1 1-1h3.5a1 1 0 0 1 1 1c0 1.25.2 2.45.57 3.57a1 1 0 0 1-.25 1z"/></svg><span id="callWhoT"></span></a></div><span class="note" id="mapNote"></span></div></div>
<section class="card" id="job"><span class="tag" id="tag"></span><p class="ok" id="secured" hidden></p><h1 id="title"></h1><p class="lead" id="body"></p><div class="table" id="jobTable" hidden></div>
<div class="pay"><label class="check" id="acceptCheck" hidden><input id="acceptFee" type="checkbox"><span id="acceptText"></span></label></div><p class="tip" id="jobTip" hidden></p>
<div id="moveBox" hidden><p class="tip" id="moveNote"></p><button class="sec" id="noMove" type="button"></button></div>
<a class="call wide" id="callContact" hidden><svg viewBox="0 0 24 24"><path d="M6.6 10.8a15.1 15.1 0 0 0 6.6 6.6l2.2-2.2a1 1 0 0 1 1-.25 11.4 11.4 0 0 0 3.6.57 1 1 0 0 1 1 1V20a1 1 0 0 1-1 1A17 17 0 0 1 3 4a1 1 0 0 1 1-1h3.5a1 1 0 0 1 1 1c0 1.25.2 2.45.57 3.57a1 1 0 0 1-.25 1z"/></svg><span id="callContactT"></span></a>
<div id="acceptRow" hidden><button class="btn" id="acceptJob" type="button"></button></div>
<div id="waitRow" hidden><button class="sec" id="checkAgain" type="button"></button></div>
<button class="sec" id="passJob" type="button" hidden></button>
<div id="arriveRow" hidden><button class="btn" id="arrived" type="button"></button></div>
<div id="pickRow" hidden><label class="codeL" for="pcode" id="pcodeL"></label><input class="code" id="pcode" inputmode="numeric" maxlength="4" autocomplete="one-time-code" placeholder="• • • •" aria-label="Pickup code"><p class="tip" id="pickTip"></p><button class="btn" id="pickup" type="button"></button></div>
<div class="loc" id="locRow" hidden><div><b id="shareLocT"></b><p id="shareLocS"></p></div><button class="sw" id="shareLoc" type="button" role="switch" aria-checked="false"></button></div>
<div id="gateRow" hidden><button class="btn" id="atGate" type="button"></button></div>
<div id="doorRow" hidden><label class="codeL" for="code" id="codeL"></label><input class="code" id="code" inputmode="numeric" maxlength="6" autocomplete="one-time-code" placeholder="• • • • • •" aria-label="Buyer’s code"><p class="tip" id="codeTip"></p><button class="btn" id="delivered" type="button"></button></div>
<button class="sec" id="cantDeliver" type="button" hidden></button>
<div id="cantBox" hidden><div class="why" role="radiogroup"><label><input type="radio" name="why" id="cUNREACHABLE"><span id="cUNREACHABLET"></span></label><label><input type="radio" name="why" id="cREFUSED"><span id="cREFUSEDT"></span></label><label><input type="radio" name="why" id="cWRONG_ADDRESS"><span id="cWRONG_ADDRESST"></span></label><label><input type="radio" name="why" id="cITEM_PROBLEM"><span id="cITEM_PROBLEMT"></span></label><label class="other"><span id="cantOtherL"></span><input id="cantOther" maxlength="500"></label></div>
<p class="tip" id="doorWait" hidden></p><p class="tip" id="cantNote"></p><button class="btn" id="reportCant" type="button"></button><button class="sec" id="cantBack" type="button"></button></div>

<div id="backRow" hidden><p class="lead" id="backAsk"></p><label class="codeL" for="rcode" id="rcodeL"></label><input class="code" id="rcode" inputmode="numeric" maxlength="4" autocomplete="one-time-code" placeholder="• • • •" aria-label="Return code"><button class="btn" id="returned" type="button"></button></div><div id="sellerRow" hidden><button class="sec" id="atSellerBtn" type="button"></button><p class="tip" id="sellerWait"></p><button class="sec" id="noSellerBtn" type="button" hidden></button></div><p class="tip" id="newAddr" hidden></p><p class="tip" id="extraWait" hidden></p><div id="returnRow" hidden><button class="sec" id="resume" type="button"></button></div><p class="tip" id="lastTry" hidden></p>
</section>
<section class="card pay" id="pay" hidden><h2 id="payTitle"></h2><p id="payStatus"></p>
<div id="payForm" hidden><p id="payHelp"></p>
<div id="idFields" hidden><label for="idType" id="idTypeL"></label><select id="idType"><option value="NIN">NIN</option><option value="BVN">BVN</option></select><label for="identifier" id="identifierL"></label><input id="identifier" inputmode="numeric" maxlength="11" autocomplete="off"><label for="selfie" id="selfieL"></label><input id="selfie" type="file" accept="image/*" capture="user"></div>
<div id="bankFields" hidden><label for="bank" id="bankL"></label><select id="bank"><option value="">…</option></select><label for="account" id="accountL"></label><input id="account" inputmode="numeric" maxlength="10" autocomplete="off"><p class="acct" id="acctName" role="status" hidden></p></div>
<p class="tip" id="bankNext" hidden></p><button class="btn" id="payee" type="button"></button></div><a class="sec" id="backWa" hidden></a></section>
<section class="card" id="help" hidden><h2 id="helpTitle"></h2>
<a class="hr" id="callSeller"><svg viewBox="0 0 24 24"><path d="M6.6 10.8a15.1 15.1 0 0 0 6.6 6.6l2.2-2.2a1 1 0 0 1 1-.25 11.4 11.4 0 0 0 3.6.57 1 1 0 0 1 1 1V20a1 1 0 0 1-1 1A17 17 0 0 1 3 4a1 1 0 0 1 1-1h3.5a1 1 0 0 1 1 1c0 1.25.2 2.45.57 3.57a1 1 0 0 1-.25 1z"/></svg><span id="callSellerT"></span><svg class="chev" viewBox="0 0 24 24"><path d="m9 6 6 6-6 6" fill="none" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/></svg></a>
<div class="prob" id="beforeRow" hidden><button class="sec" id="pSeller" type="button"></button><button class="sec" id="pCantGo" type="button"></button></div>
<div class="prob"><input id="note" maxlength="500"><button id="problem" type="button"></button></div></section>
<p class="foot" id="footer"></p>
</main>
<script nonce="${nonce}">
const T={
en:{goPaid:'Extra {f} paid · go again',moveDone:'The buyer changed the address{k}. The new address is at the top, with the map.',moveWait:'The buyer wants to change the address{k}. They pay {f} extra first. Keep going to the first address until then.',moveKm:' ({k} km from the first)',moveIn:' (to {a})',noMove:'Can’t go to the new address',goNew:'Go to the new address',newAddr:'The buyer gave a new address: {a}{k}. Go there, or carry on back to the seller.',newKm:', {k} km from you',extraWait:'The buyer has been asked to pay {f} extra. Keep heading back to the seller; if they pay, you choose here.',atSellerBtn:'I’m at the seller',noSellerBtn:'Seller not here: confirm with my location',sellerWait:'If the seller doesn’t give you the code by {t}, you can confirm the return with your location.',doorWaitAt:'“Buyer not picking up” opens at {t}. Cleer is calling the buyer.',doorFirst:'Tap “I’m at the gate” first. Cleer calls the buyer for you.',lastTry:'That was the last try. Take the parcel back to the seller.',sGo:'Go',sHand:'Hand over',returnLine:'Return trip · back to {s}',allDone:'All done',pcodeL:'Seller’s 4-digit pickup code',codeL:'Buyer’s 6-digit code',rcodeL:'Seller’s 4-digit return code',returnedBtn:'Confirm return',acceptFor:'Accept job · {f}',pSeller:'Seller not here, or parcel not ready',pCantGo:'I can’t do this job (bike broke down)',addBankBody:'Add your bank to receive your fee.',introSub:'One step at a time. No app needed.',introSafe:'Cleer will never ask you for money to take a job.',km:'about {k} km',waitBody:'Fee accepted. Waiting for it to be paid. This page changes by itself when it is.',waitNote:'When it’s paid you’ll also get a text: “Your fee is secured. Go and pick up the parcel.”',checkAgain:'Check again',secured:'Your fee is secured.',pickTip:'The code proves you collected it. If the box is open or damaged, don’t take it. Tap Help.',locSub:'So the buyer can see you coming. Stops when you finish.',codeTip:'Never share or guess a code. If the buyer won’t give it, don’t hand over the parcel.',cantBody:'Choose why. Keep the parcel safe.',cantNote:'Taking it back: if {b} calls you, tap “Buyer called, go again”. If not, take it back to {s}.',chooseWhy:'Choose why, or write the problem.',other:'Other problem: write it here',rPerson:'Person',backAsk:'Give the parcel back to {s}. Ask for their 4-digit return code and type it here.',bankNext:'Next time you won’t be asked again: your fee goes straight to this account.',addYourBank:'Add your bank',forJob:'For job {r} · {f}',bankShow:'We show you the account name before any money moves. Check that it is yours.',sendMy:'Send my {f}',sentWay:'Sent · {f} is on its way',bankSoon:'Bank added. Your {f} is sent to it after a short safety check.',bankSaved:'Bank added. Your {f} is paid there once the buyer’s code is accepted.',paidTo:'{n} •••• {l}',tickFee:'Tick “I accept {f}” first.',pass:'Not for me',passed:'Job passed on · thank you',acctName:'Account name: {n}',acctCheck:'Check that this account is yours. No money moves until you send.',backWa:'Back to WhatsApp',loading:'Checking your delivery…',offline:'No network. We’ll send it when you’re back.',introTitle:'How a Cleer delivery works',intro1:'1. Collect the parcel. The seller gives you a 4-digit code.',intro2:'2. Take it to the buyer. Let them check it in front of you.',intro3:'3. Type the buyer’s 6-digit code. Done. Your fee goes to your bank.',introOk:'OK, got it',
newJob:'New delivery job',newJobBody:'Pick up a parcel from {s}.',accept:'Accept job',atPickup:'At pickup',imHere:'I’m here',pickAsk:'Ask {s} for the 4-digit code.',havePicked:'I have the parcel',rTo:'Deliver to',askDrop:'No address yet. Call {s} to ask where to deliver it.',askWhere:'No address yet. Call {s} to ask where to collect it.',stepOf:'Step {n} of 5',sAccept:'Accept',sPickup:'Pickup',sCollect:'Collect',sDeliver:'Deliver',sReturn:'Return',sDone:'Done',helpLink:'Help',tNew:'Accept the job',tGo:'Go to the seller',tCode:'Collect the parcel',tDeliver:'Take it to the buyer',tDoor:'Hand it over',tReturn:'Returning',tHold:'On hold',tWait:'Waiting',tDone:'Done',tClosed:'Closed',acceptHint:'Accepting links this job to your number. No app needed.',headTo:'Head to {s}',goBody:'Tap “I’m here” when you get there. {s} is told you’ve arrived.',pickBody:'Check the sealed parcel, then type the code {s} gives you. Don’t take it without the code.',doorHead:'Ask {b} for the 6-digit code',rPickup:'Pickup',rDrop:'Drop-off',rItem:'Item',rGet:'You get',payDirect:'Paid by {s} directly',feeSafe:'{f} · Cleer pays it to your bank',toPickup:'To pickup · {s}',toB:'To {b}',backTo:'Back to {s}',startMaps:'Start in Google Maps',mapsNote:'Directions open in Google Maps',footer:'No app needed. Cleer holds the buyer’s money until their code works.',
toBuyer:'Take it to {b}',toBuyerBody:'Call {b} if you can’t find the place.',atGate:'I’m at the gate',door:'At the door',doorTip:'Let {b} check the parcel in front of you. Keep it until the code works.',done:'Done',confirm:'Confirm delivery',
delivered:'Delivered ✓',deliveredBody:'Thank you.',returning:'Taking it back',returningBody:'If {b} calls you, tap the button below. If not, take it back to {s}.',resume:'Buyer called, go again',returned:'Parcel returned',returnedBody:'Thank you. Cleer will sort out what happens next.',
issue:'Problem reported',issueBody:'Wait for {s} or Cleer to call you.',closed:'This delivery is closed.',waitFee:'Wait: your delivery fee hasn’t been paid yet. Don’t pick up.',
call:'Call {n}',maps:'Open in Google Maps',item:'Parcel: {i}',fee:'You earn {f}',feePaid:'Your {f} is paid to your bank once the buyer’s code is accepted.',
help:'Need help?',notDelivered:'I couldn’t deliver',rUNREACHABLE:'Buyer not picking up',rREFUSED:'Buyer refused it',rWRONG_ADDRESS:'Wrong address',rITEM_PROBLEM:'Problem with the parcel',
notePh:'Other problem: write it here',problem:'Report problem',location:'Share my location',stop:'Stop sharing',seller:'the seller',buyer:'the buyer',
payTitle:'Your delivery fee',payHelp:'Your fee is kept safe and paid to your bank account in your own name.',idType:'ID type',identifier:'11-digit NIN or BVN',selfie:'Selfie',bank:'Bank',account:'Account number',acceptFee:'I accept {f} for this delivery.',payee:'Accept fee',
pay_AWAITING_RECIPIENT:'Accept your fee. You add your bank after the delivery.',bankDue:'Delivered. Add your bank to receive your fee.',bankHelp:'Use an account in your own name. We check your NIN or BVN once, with a selfie.',addBank:'Add bank and receive {f}',pay_AWAITING_FUNDING:'Fee accepted. Waiting for it to be paid. Don’t pick up yet.',pay_FUNDED:'Your fee is secured.',pay_IN_PROGRESS:'Your fee is secured.',pay_READY_FOR_RELEASE:'Delivered. Your payout is being prepared.',pay_PROCESSING_RELEASE:'Your payout is being sent.',pay_RELEASED:'Paid to your bank account.',pay_DISPUTED:'Your fee is on hold while Cleer checks a problem.',pay_CANCELLED:'This fee was cancelled.',pay_REJECTED:'This fee was cancelled.'},
pcm:{goPaid:'Extra {f} don pay · go again',moveDone:'Buyer don change address{k}. The new address dey for top, with the map.',moveWait:'Buyer wan change address{k}. E go pay {f} extra first. Dey go the first address until then.',moveKm:' ({k} km from the first one)',moveIn:' (to {a})',noMove:'I no fit go the new address',goNew:'Go the new address',newAddr:'Buyer don give new address: {a}{k}. Go there, or dey go back to seller.',newKm:', {k} km from you',extraWait:'We don ask buyer make e pay {f} extra. Dey go back to seller; if e pay, you go choose here.',atSellerBtn:'I don reach seller place',noSellerBtn:'Seller no dey: confirm with my location',sellerWait:'If seller no give you the code by {t}, you fit confirm with your location.',doorWaitAt:'“Buyer no pick call” go open by {t}. Cleer dey call the buyer.',doorFirst:'Tap “I’m at the gate” first. Cleer go call the buyer for you.',lastTry:'Na the last try be that. Carry the parcel back to seller.',sGo:'Go',sHand:'Give am',returnLine:'Return trip · back to {s}',allDone:'E don finish',pcodeL:'Seller 4-digit pickup code',codeL:'Buyer 6-digit code',rcodeL:'Seller 4-digit return code',returnedBtn:'Confirm say you don return am',acceptFor:'Accept the work · {f}',pSeller:'Seller no dey, or parcel never ready',pCantGo:'I no fit do this work (my bike spoil)',addBankBody:'Add your bank make you collect your money.',introSub:'Three steps. You no need app.',introSafe:'Cleer no go ever ask you make you pay money to collect work.',km:'like {k} km',waitBody:'You don accept the money. We dey wait make dem pay am. This page go change by itself when dem pay.',waitNote:'When dem pay, you go also get text: “Your money don secure. Go collect the parcel.”',checkAgain:'Check again',secured:'Your money don secure.',pickTip:'The code show say you collect am. If the box open or spoil, no collect am. Tap Help.',locSub:'Make buyer see as you dey come. E go stop when you finish.',codeTip:'No share or guess any code. If buyer no gree give you code, no give am the parcel.',cantBody:'Choose why. Keep the parcel well.',cantNote:'Carry am go back: if {b} call you, tap “Buyer don call, go again”. If not, carry am back go {s}.',chooseWhy:'Choose why, or write the wahala.',other:'Another wahala: write am here',rPerson:'Person',backAsk:'Give {s} back the parcel. Ask dem for their 4-digit return code, type am here.',bankNext:'Next time we no go ask you again: your money go enter this account straight.',addYourBank:'Add your bank',forJob:'For work {r} · {f}',bankShow:'We go show you the account name before any money move. Check say na your own.',sendMy:'Send my {f}',sentWay:'E don go · {f} dey come',bankSoon:'Bank don add. Your {f} go enter am after small safety check.',bankSaved:'Bank don add. Your {f} go enter there once buyer code work.',tickFee:'Tick “I accept {f}” first.',pass:'No be for me',passed:'You don pass the work · thank you',acctName:'Account name: {n}',acctCheck:'Check say na your own account. Money no go move till you send.',backWa:'Go back to WhatsApp',loading:'We dey check your delivery…',offline:'Network no dey. We go send am when e come back.',introTitle:'How Cleer delivery dey work',intro1:'1. Collect the parcel. Seller go give you 4-digit code.',intro2:'2. Carry am go meet buyer. Make dem check am for your front.',intro3:'3. Type buyer 6-digit code. E don finish. Your money go enter your bank.',introOk:'I don understand',
newJob:'New delivery work',newJobBody:'Collect parcel from {s}.',accept:'Accept the work',atPickup:'For pickup',imHere:'I don reach',pickAsk:'Ask {s} for the 4-digit code.',havePicked:'I don collect am',rTo:'Deliver go',askDrop:'No address yet. Call {s} make e tell you where to carry am go.',askWhere:'No address yet. Call {s} make e tell you where to collect am.',stepOf:'Step {n} of 5',sAccept:'Accept',sPickup:'Pickup',sCollect:'Collect',sDeliver:'Deliver',sReturn:'Return',sDone:'Finish',helpLink:'Help',tNew:'Accept the work',tGo:'Go meet the seller',tCode:'Collect the parcel',tDeliver:'Carry am go buyer',tDoor:'Give am to buyer',tReturn:'Dey carry am back',tHold:'E dey wait',tWait:'Dey wait',tDone:'E don finish',tClosed:'E don close',acceptHint:'If you accept, this work go join your number. You no need app.',headTo:'Go meet {s}',goBody:'Tap “I don reach” when you reach. We go tell {s} say you don come.',pickBody:'Check the parcel well, then type the code {s} give you. No carry am without the code.',doorHead:'Ask {b} for the 6-digit code',rPickup:'Pickup',rDrop:'Drop-off',rItem:'Item',rGet:'You go get',payDirect:'{s} go pay you by hand',feeSafe:'{f} · Cleer go pay am enter your bank',toPickup:'Go collect · {s}',toB:'Go {b}',backTo:'Carry am back to {s}',startMaps:'Start for Google Maps',mapsNote:'Google Maps go show you the road',footer:'You no need app. Cleer dey hold buyer money until the code work.',
toBuyer:'Carry am go give {b}',toBuyerBody:'Call {b} if you no see the place.',atGate:'I dey the gate',door:'For the door',doorTip:'Make {b} check the parcel for your front. Hold am till the code work.',done:'E don finish',confirm:'Confirm delivery',
delivered:'E don deliver ✓',deliveredBody:'Thank you.',returning:'Dey carry am back',returningBody:'If {b} call you, press the button for down. If e no call, carry am back to {s}.',resume:'Buyer don call, make I go again',returned:'Parcel don go back',returnedBody:'Thank you. Cleer go handle the rest.',
issue:'Problem don report',issueBody:'Wait make {s} or Cleer call you.',closed:'This delivery don close.',waitFee:'Dem never pay your money. No collect parcel yet.',
call:'Call {n}',maps:'Open am for Google Maps',item:'Parcel: {i}',fee:'You go collect {f}',feePaid:'Dem go pay your {f} enter your bank once buyer code work.',
help:'You need help?',notDelivered:'I no fit deliver',rUNREACHABLE:'Buyer no dey pick call',rREFUSED:'Buyer no gree collect',rWRONG_ADDRESS:'Address no correct',rITEM_PROBLEM:'Parcel get problem',
notePh:'Other problem: write am here',problem:'Report problem',location:'Share where I dey',stop:'Stop to share',seller:'the seller',buyer:'the buyer',
payTitle:'Your delivery money',payHelp:'Cleer go keep your money safe, pay am enter bank account wey dey your own name.',idType:'ID type',identifier:'11-digit NIN or BVN',selfie:'Selfie',bank:'Bank',account:'Account number',acceptFee:'I gree to collect {f} for this delivery.',payee:'Accept the money',
pay_AWAITING_RECIPIENT:'Accept your money. You go add your bank after delivery.',bankDue:'You don deliver. Add your bank make you collect your money.',bankHelp:'Use account wey dey your own name. We go check your NIN or BVN one time, with selfie.',addBank:'Add bank, collect {f}',pay_AWAITING_FUNDING:'You don accept. Dem never pay am. No collect parcel yet.',pay_FUNDED:'Your money don secure.',pay_IN_PROGRESS:'Your money don secure.',pay_READY_FOR_RELEASE:'E don deliver. Dem dey prepare your payment.',pay_PROCESSING_RELEASE:'Dem dey send your money.',pay_RELEASED:'Dem don pay am enter your bank.',pay_DISPUTED:'Your money dey on hold while Cleer dey check one problem.',pay_CANCELLED:'Dem cancel this money.',pay_REJECTED:'Dem cancel this money.'},
yo:{pass:'Kì í ṣe tèmi',passed:'O ti fi iṣẹ́ náà sílẹ̀ · o ṣé',acctName:'Orúkọ àkáǹtì: {n}',acctCheck:'Ṣàyẹ̀wò pé àkáǹtì rẹ ni. Owó kò ní lọ títí o fi fi ránṣẹ́.',backWa:'Padà sí WhatsApp',loading:'À ń wo ìfijíṣẹ́ rẹ…',offline:'Kò sí nẹ́tíwọ̀ọ̀kì. A ó fi ránṣẹ́ nígbà tó bá dé.',introTitle:'Bí ìfijíṣẹ́ Cleer ṣe ń ṣiṣẹ́',intro1:'1. Gba ẹrù náà. Olùtajà yóò fún ọ ní kóòdù oní-nọ́mbà 4.',intro2:'2. Gbé e lọ fún olùrà. Jẹ́ kí wọ́n yẹ̀ ẹ́ wò níwájú rẹ.',intro3:'3. Tẹ kóòdù oní-nọ́mbà 6 ti olùrà. Ó parí.',introOk:'Ó yé mi',
newJob:'Iṣẹ́ ìfijíṣẹ́ tuntun',newJobBody:'Gba ẹrù lọ́wọ́ {s}.',accept:'Gba iṣẹ́ náà',atPickup:'Níbi ìgbàwọlé',imHere:'Mo ti dé',pickAsk:'Béèrè kóòdù oní-nọ́mbà 4 lọ́wọ́ {s}.',havePicked:'Mo ti gba ẹrù náà',rTo:'Fi jíṣẹ́ sí',askDrop:'Kò sí àdírẹ́sì síbẹ̀. Pe {s} láti béèrè ibi tí o máa gbé e lọ.',askWhere:'Kò sí àdírẹ́sì síbẹ̀. Pe {s} láti béèrè ibi tí o ti máa gbà á.',stepOf:'Ìgbésẹ̀ {n} nínú 5',sAccept:'Gbà',sPickup:'Lọ gbà',sCollect:'Gbé e',sDeliver:'Fi jíṣẹ́',sReturn:'Dá padà',sDone:'Ó parí',helpLink:'Ìrànlọ́wọ́',tNew:'Iṣẹ́ tuntun',tGo:'Lọ gbà á',tCode:'Kóòdù ìgbàwọlé',tDeliver:'Ń fi jíṣẹ́',tDoor:'Gba kóòdù',tReturn:'Ń dá a padà',tHold:'Ó dúró',tWait:'Ń dúró',tDone:'Ó parí',tClosed:'Ó ti parí',acceptHint:'Tí o bá gbà á, iṣẹ́ yìí máa so mọ́ nọ́mbà rẹ. O kò nílò app.',headTo:'Lọ bá {s}',goBody:'Tẹ “Mo ti dé” nígbà tí o bá dé. A ó sọ fún {s} pé o ti dé.',pickBody:'Ṣàyẹ̀wò ẹrù tí a dì, lẹ́yìn náà tẹ kóòdù tí {s} fún ọ. Má ṣe gbé e láìsí kóòdù.',doorHead:'Béèrè kóòdù oní-nọ́mbà 6 lọ́wọ́ {b}',rPickup:'Ibi ìgbàwọlé',rDrop:'Ibi ìfijíṣẹ́',rItem:'Ẹrù',rGet:'O máa gbà',payDirect:'{s} ni yóò san án fún ọ tààrà',feeSafe:'{f} · Cleer máa san án sí bánkì rẹ',toPickup:'Sí ibi ìgbàwọlé · {s}',toB:'Sí {b}',backTo:'Padà sí {s}',startMaps:'Bẹ̀rẹ̀ ní Google Maps',mapsNote:'Google Maps máa fi ọ̀nà hàn ọ́',footer:'O kò nílò app. Cleer di owó olùrà mú títí kóòdù rẹ̀ yóò fi ṣiṣẹ́.',
toBuyer:'Gbé e lọ fún {b}',toBuyerBody:'Pe {b} tí o kò bá rí ibẹ̀.',atGate:'Mo wà ní ẹnu ọ̀nà',door:'Ní ẹnu ọ̀nà',doorTip:'Jẹ́ kí {b} yẹ ẹrù náà wò níwájú rẹ. Dì í mú títí kóòdù yóò fi ṣiṣẹ́.',done:'Ó parí',
delivered:'A ti fi jíṣẹ́ ✓',deliveredBody:'O ṣé.',returning:'Ó ń dá a padà',returningBody:'Tí {b} bá pè ọ́, tẹ bọ́tìnì ìsàlẹ̀. Bí bẹ́ẹ̀ kọ́, dá a padà fún {s}.',resume:'Olùrà ti pè, mo tún ń lọ',returned:'A ti dá ẹrù padà',returnedBody:'O ṣé. Cleer yóò bójútó èyí tó kù.',
issue:'A ti sọ ìṣòro',issueBody:'Dúró kí {s} tàbí Cleer pè ọ́.',closed:'Ìfijíṣẹ́ yìí ti parí.',waitFee:'A kò tí ì san owó rẹ. Má ṣe gba ẹrù síbẹ̀.',
call:'Pe {n}',maps:'Ṣí i ní Google Maps',item:'Ẹrù: {i}',fee:'O máa gba {f}',feePaid:'A ó san {f} rẹ sí ilé ìfowópamọ́ rẹ nígbà tí kóòdù olùrà bá ṣiṣẹ́.',
help:'Ṣé o nílò ìrànlọ́wọ́?',notDelivered:'Mi ò lè fi jíṣẹ́',rUNREACHABLE:'Olùrà kò gbé fóònù',rREFUSED:'Olùrà kọ̀ ọ́',rWRONG_ADDRESS:'Àdírẹ́sì kò tọ̀nà',rITEM_PROBLEM:'Ẹrù náà ní ìṣòro',
notePh:'Ìṣòro mìíràn: kọ ọ́ síbí',problem:'Sọ ìṣòro',location:'Pín ibi tí mo wà',stop:'Dá pípín dúró',seller:'olùtajà',buyer:'olùrà',
payTitle:'Owó ìfijíṣẹ́ rẹ',payHelp:'Cleer yóò pa owó rẹ mọ́, yóò sì san án sí àkáǹtì ní orúkọ rẹ.',idType:'Irú ìdánimọ̀',identifier:'NIN tàbí BVN oní-nọ́mbà 11',selfie:'Fọ́tò ojú rẹ',bank:'Ilé ìfowópamọ́',account:'Nọ́mbà àkáǹtì',acceptFee:'Mo gbà {f} fún ìfijíṣẹ́ yìí.',payee:'Gba owó náà',
pay_AWAITING_RECIPIENT:'Gba owó rẹ. O máa fi àkáǹtì rẹ kún un lẹ́yìn ìfijíṣẹ́.',bankDue:'O ti fi jíṣẹ́. Fi àkáǹtì rẹ kún un láti gba owó rẹ.',bankHelp:'Lo àkáǹtì ní orúkọ rẹ. A máa ṣàyẹ̀wò NIN tàbí BVN rẹ lẹ́ẹ̀kan, pẹ̀lú fọ́tò ojú rẹ.',addBank:'Fi àkáǹtì kún un, gba {f}',pay_AWAITING_FUNDING:'O ti gbà. A kò tí ì san án. Má ṣe gba ẹrù síbẹ̀.',pay_FUNDED:'Owó rẹ wà ní ààbò.',pay_IN_PROGRESS:'Owó rẹ wà ní ààbò.',pay_READY_FOR_RELEASE:'A ti fi jíṣẹ́. À ń múra owó rẹ.',pay_PROCESSING_RELEASE:'À ń fi owó rẹ ránṣẹ́.',pay_RELEASED:'A ti san án sí àkáǹtì rẹ.',pay_DISPUTED:'Owó rẹ dúró nígbà tí Cleer ń wo ìṣòro kan.',pay_CANCELLED:'A ti fagilé owó yìí.',pay_REJECTED:'A ti fagilé owó yìí.'},
ha:{pass:'Ba nawa ba ne',passed:'Ka bar aikin · na gode',acctName:'Sunan asusu: {n}',acctCheck:'Duba cewa asusunka ne. Babu kuɗin da zai motsa har sai ka tura.',backWa:'Koma WhatsApp',loading:'Muna duba isar da kayanka…',offline:'Babu network. Za mu tura idan ya dawo.',introTitle:'Yadda isar da kaya na Cleer yake aiki',intro1:'1. Karɓi kayan. Mai sayarwa zai ba ka lamba mai lambobi 4.',intro2:'2. Kai wa mai saye. Bari ya duba a gabanka.',intro3:'3. Rubuta lambar mai saye mai lambobi 6. An gama.',introOk:'Na gane',
newJob:'Sabon aikin kai kaya',newJobBody:'Karɓi kaya daga {s}.',accept:'Karɓi aikin',atPickup:'A wurin karɓa',imHere:'Na iso',pickAsk:'Tambayi {s} lambar mai lambobi 4.',havePicked:'Na karɓi kayan',rTo:'Kai zuwa',askDrop:'Babu adireshi tukuna. Kira {s} ka tambayi inda za ka kai.',askWhere:'Babu adireshi tukuna. Kira {s} ka tambayi inda za ka karɓa.',stepOf:'Mataki {n} cikin 5',sAccept:'Karɓa',sPickup:'Je karɓa',sCollect:'Ɗauka',sDeliver:'Kai',sReturn:'Mayar',sDone:'An gama',helpLink:'Taimako',tNew:'Sabon aiki',tGo:'Je ka karɓa',tCode:'Lambar karɓa',tDeliver:'Ana kai wa',tDoor:'Karɓi lambar',tReturn:'Ana mayarwa',tHold:'An dakata',tWait:'Ana jira',tDone:'An gama',tClosed:'An rufe',acceptHint:'Idan ka karɓa, aikin zai haɗu da lambarka. Ba ka buƙatar app.',headTo:'Je wurin {s}',goBody:'Danna “Na iso” idan ka isa. Za a gaya wa {s} cewa ka iso.',pickBody:'Duba kayan da aka rufe, sannan ka rubuta lambar da {s} ya ba ka. Kada ka ɗauka ba tare da lambar ba.',doorHead:'Tambayi {b} lambar mai lambobi 6',rPickup:'Wurin karɓa',rDrop:'Wurin kai wa',rItem:'Kaya',rGet:'Za ka samu',payDirect:'{s} ne zai biya ka kai tsaye',feeSafe:'{f} · Cleer zai biya a bankinka',toPickup:'Zuwa wurin karɓa · {s}',toB:'Zuwa {b}',backTo:'Koma wurin {s}',startMaps:'Fara a Google Maps',mapsNote:'Google Maps zai nuna maka hanya',footer:'Ba ka buƙatar app. Cleer na riƙe kuɗin mai saye har lambarsa ta yi aiki.',
toBuyer:'Kai wa {b}',toBuyerBody:'Kira {b} idan baka ga wurin ba.',atGate:'Ina bakin ƙofa',door:'A bakin ƙofa',doorTip:'Bari {b} ya duba kayan a gabanka. Riƙe shi har lambar ta yi aiki.',done:'An gama',
delivered:'An kai ✓',deliveredBody:'Na gode.',returning:'Ana mayar da shi',returningBody:'Idan {b} ya kira ka, danna maɓallin ƙasa. Idan ba haka ba, mayar wa {s}.',resume:'Mai saye ya kira, zan sake zuwa',returned:'An mayar da kayan',returnedBody:'Na gode. Cleer za ta kula da sauran.',
issue:'An ba da rahoton matsala',issueBody:'Jira {s} ko Cleer su kira ka.',closed:'An rufe wannan isarwa.',waitFee:'Ba a biya kuɗinka ba tukuna. Kada ka karɓi kaya yanzu.',
call:'Kira {n}',maps:'Buɗe a Google Maps',item:'Kaya: {i}',fee:'Za ka samu {f}',feePaid:'Za a biya {f} naka a asusun bankinka da zarar lambar mai saye ta yi aiki.',
help:'Kana bukatar taimako?',notDelivered:'Ban iya kaiwa ba',rUNREACHABLE:'Mai saye baya ɗaukar waya',rREFUSED:'Mai saye ya ƙi',rWRONG_ADDRESS:'Adireshi ba daidai ba',rITEM_PROBLEM:'Kayan suna da matsala',
notePh:'Wata matsala: rubuta a nan',problem:'Ba da rahoto',location:'Raba inda nake',stop:'Daina rabawa',seller:'mai sayarwa',buyer:'mai saye',
payTitle:'Kuɗin isar da kayanka',payHelp:'Cleer za ta tsare kuɗinka ta biya a asusun da ke da sunanka.',idType:'Nau’in shaida',identifier:'NIN ko BVN mai lambobi 11',selfie:'Hoton fuska',bank:'Banki',account:'Lambar asusu',acceptFee:'Na yarda da {f} don wannan isarwa.',payee:'Karɓi kuɗin',
pay_AWAITING_RECIPIENT:'Karɓi kuɗinka. Za ka saka bankinka bayan isarwa.',bankDue:'Ka kai. Saka bankinka don karɓar kuɗinka.',bankHelp:'Yi amfani da asusu mai sunanka. Za mu duba NIN ko BVN ɗinka sau ɗaya, da hoton fuska.',addBank:'Saka banki, karɓi {f}',pay_AWAITING_FUNDING:'Ka yarda. Ba a biya ba tukuna. Kada ka karɓi kaya yanzu.',pay_FUNDED:'Kuɗinka sun tsaru.',pay_IN_PROGRESS:'Kuɗinka sun tsaru.',pay_READY_FOR_RELEASE:'An kai. Ana shirya kuɗinka.',pay_PROCESSING_RELEASE:'Ana tura kuɗinka.',pay_RELEASED:'An biya a asusun bankinka.',pay_DISPUTED:'Kuɗinka suna jira yayin da Cleer ke duba matsala.',pay_CANCELLED:'An soke wannan kuɗi.',pay_REJECTED:'An soke wannan kuɗi.'},
ig:{pass:'Ọ bụghị nke m',passed:'Ị hapụla ọrụ a · daalụ',acctName:'Aha akaụntụ: {n}',acctCheck:'Lelee na ọ bụ akaụntụ gị. Ego agaghị aga ruo mgbe ị zitere.',backWa:'Laghachi na WhatsApp',loading:'Anyị na-elele nnyefe gị…',offline:'Enweghị netwọk. Anyị ga-eziga ya mgbe ọ lọghachiri.',introTitle:'Otú nnyefe Cleer si arụ ọrụ',intro1:'1. Nara ngwongwo ahụ. Onye na-ere ga-enye gị koodu ọnụọgụ 4.',intro2:'2. Buru ya gaa nye onye na-azụ. Ka ha lelee ya n’ihu gị.',intro3:'3. Tinye koodu ọnụọgụ 6 nke onye na-azụ. Ọ gwụla.',introOk:'Aghọtala m',
newJob:'Ọrụ nnyefe ọhụrụ',newJobBody:'Nara ngwongwo n’aka {s}.',accept:'Nara ọrụ a',atPickup:'Ebe a na-anara',imHere:'Erutela m',pickAsk:'Jụọ {s} koodu ọnụọgụ 4.',havePicked:'Anaala m ngwongwo ahụ',rTo:'Bugara',askDrop:'Enweghị adreesị ugbu a. Kpọọ {s} jụọ ebe ị ga-ebuga ya.',askWhere:'Enweghị adreesị ugbu a. Kpọọ {s} jụọ ebe ị ga-anara ya.',stepOf:'Nzọụkwụ {n} n’ime 5',sAccept:'Nabata',sPickup:'Gaa nara',sCollect:'Were ya',sDeliver:'Nyefe',sReturn:'Weghachi',sDone:'Ọ gwụla',helpLink:'Enyemaka',tNew:'Ọrụ ọhụrụ',tGo:'Gaa nara ya',tCode:'Koodu nnara',tDeliver:'Na-ebuga',tDoor:'Nara koodu',tReturn:'Na-eweghachi',tHold:'Ọ kwụsịrị',tWait:'Na-eche',tDone:'Ọ gwụla',tClosed:'Emechiela',acceptHint:'Ọ bụrụ na ị nabata, ọrụ a ga-ejikọ na nọmba gị. Ịchọghị app.',headTo:'Gaa n’ebe {s} nọ',goBody:'Pịa “Erutela m” mgbe ị ruru. A ga-agwa {s} na ị bịarutela.',pickBody:'Lelee ngwongwo ahụ e kechiri, wee pịa koodu {s} nyere gị. Ewerela ya na-enweghị koodu.',doorHead:'Jụọ {b} koodu ọnụọgụ 6',rPickup:'Ebe nnara',rDrop:'Ebe nnyefe',rItem:'Ngwongwo',rGet:'Ị ga-enweta',payDirect:'{s} ga-akwụ gị ozugbo',feeSafe:'{f} · Cleer ga-akwụ ya n’ụlọ akụ gị',toPickup:'Gaa nara · {s}',toB:'Gaa {b}',backTo:'Laghachi n’ebe {s} nọ',startMaps:'Malite na Google Maps',mapsNote:'Google Maps ga-egosi gị ụzọ',footer:'Ịchọghị app. Cleer na-ejide ego onye na-azụ ruo mgbe koodu ya rụrụ ọrụ.',
toBuyer:'Buru ya gaa nye {b}',toBuyerBody:'Kpọọ {b} ma ọ bụrụ na ịhụghị ebe ahụ.',atGate:'Anọ m n’ọnụ ụzọ ama',door:'N’ọnụ ụzọ',doorTip:'Ka {b} lelee ngwongwo ahụ n’ihu gị. Jide ya ruo mgbe koodu ga-arụ ọrụ.',done:'Ọ gwụla',
delivered:'E nyefere ya ✓',deliveredBody:'Daalụ.',returning:'Na-eweghachi ya',returningBody:'Ọ bụrụ na {b} akpọọ gị, pịa bọtịnụ dị n’okpuru. Ma ọ bụghị, weghachiri {s} ya.',resume:'Onye na-azụ akpọọla, m ga-agakwa ọzọ',returned:'Eweghachila ngwongwo',returnedBody:'Daalụ. Cleer ga-elekọta ihe fọdụrụ.',
issue:'Akọọla nsogbu',issueBody:'Chere ka {s} ma ọ bụ Cleer kpọọ gị.',closed:'Nnyefe a emechiela.',waitFee:'A kwụbeghị ụgwọ gị. Anaghị ngwongwo ugbu a.',
call:'Kpọọ {n}',maps:'Mepee na Google Maps',item:'Ngwongwo: {i}',fee:'Ị ga-enweta {f}',feePaid:'A ga-akwụ {f} gị n’akaụntụ gị ozugbo koodu onye na-azụ rụrụ ọrụ.',
help:'Ị chọrọ enyemaka?',notDelivered:'Enweghị m ike inyefe ya',rUNREACHABLE:'Onye na-azụ anaghị aza ekwentị',rREFUSED:'Onye na-azụ jụrụ ya',rWRONG_ADDRESS:'Adreesị ezighi ezi',rITEM_PROBLEM:'Ngwongwo ahụ nwere nsogbu',
notePh:'Nsogbu ọzọ: dee ya ebe a',problem:'Kọọ nsogbu',location:'Kesaa ebe m nọ',stop:'Kwụsị ịkesa',seller:'onye na-ere',buyer:'onye na-azụ',
payTitle:'Ụgwọ nnyefe gị',payHelp:'Cleer ga-echekwa ego gị, kwụọ ya n’akaụntụ dị n’aha gị.',idType:'Ụdị njirimara',identifier:'NIN ma ọ bụ BVN ọnụọgụ 11',selfie:'Foto ihu gị',bank:'Ụlọ akụ',account:'Nọmba akaụntụ',acceptFee:'Anabatara m {f} maka nnyefe a.',payee:'Nabata ego ahụ',
pay_AWAITING_RECIPIENT:'Nabata ego gị. Ị ga-etinye akaụntụ gị mgbe nnyefe gasịrị.',bankDue:'I nyefere ya. Tinye akaụntụ gị ka ị nata ego gị.',bankHelp:'Jiri akaụntụ dị n’aha gị. Anyị ga-enyocha NIN ma ọ bụ BVN gị otu ugboro, ya na foto ihu gị.',addBank:'Tinye akaụntụ, nata {f}',pay_AWAITING_FUNDING:'Ị nabatala. A kwụbeghị ya. Anaghị ngwongwo ugbu a.',pay_FUNDED:'Ego gị dị nchebe.',pay_IN_PROGRESS:'Ego gị dị nchebe.',pay_READY_FOR_RELEASE:'E nyefere ya. A na-akwado ego gị.',pay_PROCESSING_RELEASE:'A na-eziga ego gị.',pay_RELEASED:'A kwụọla ya n’akaụntụ gị.',pay_DISPUTED:'Ego gị kwụsịrị ka Cleer na-elele nsogbu.',pay_CANCELLED:'Akagbuola ego a.',pay_REJECTED:'Akagbuola ego a.'}};
const $=id=>document.getElementById(id),status=$('status'),message=$('message');
// The message sits at the top of the page. A rider who is scrolled down at a button would never see a refusal, so a new message is brought into view.
let shownMessage='';if(typeof MutationObserver!=='undefined')new MutationObserver(()=>{const m=message.textContent||'';if(m&&m!==shownMessage)message.scrollIntoView({block:'center',behavior:'smooth'});shownMessage=m;}).observe(message,{childList:true});
const store=(()=>{try{return window.localStorage||null;}catch(e){return null;}})();
// The link's secret comes in the address after #. It is kept on this phone so a reload or a killed tab still works.
let token=location.hash.slice(1);if(token){try{store&&store.setItem('cleerRiderToken',token);}catch(e){}}else{try{token=(store&&store.getItem('cleerRiderToken'))||'';}catch(e){token='';}}
history.replaceState(null,'',location.pathname+location.search);
let lang=(store&&store.getItem('cleerRiderLang'))||'en';if(!T[lang])lang='en';const LANGS=['en','pcm','yo','ha','ig'];
// Opened from WhatsApp at the bank step: only the fee card, with a way back to the chat.
const bankView=location.search.indexOf('view=bank')>=0,chatNo=(new URLSearchParams(location.search).get('chat')||'').replace(/\\D/g,'');
if(/^[1-9]\\d{9,14}$/.test(chatNo)){$('backWa').href='https://wa.me/'+chatNo;$('backWa').hidden=false;}
let cant=false,nameOk='',busy=false,watch=null,last=0,current=null,banksLoaded=false,nextPoll=0,quiet=0,lastSnap='';
const t=(k,v)=>{let s=(T[lang]&&T[lang][k])||T.en[k]||k;for(const n in (v||{}))s=s.split('{'+n+'}').join(v[n]);return s.replace(/\\.\\./g,'.');};
const naira=n=>'₦'+Number(n).toLocaleString('en-NG',{maximumFractionDigits:2});
const show=(id,on)=>{$(id).hidden=!on;};
const ST={atSellerBtn:'atSellerBtn',noSellerBtn:'noSellerBtn',pcodeL:'pcodeL',codeL:'codeL',rcodeL:'rcodeL',returned:'returnedBtn',pSeller:'pSeller',pCantGo:'pCantGo',introSub:'introSub',introSafe:'introSafe',checkAgain:'checkAgain',pickTip:'pickTip',codeTip:'codeTip',shareLocT:'location',shareLocS:'locSub',cantDeliver:'notDelivered',reportCant:'problem',cantBack:'resume',cantOtherL:'other',cUNREACHABLET:'rUNREACHABLE',cREFUSEDT:'rREFUSED',cWRONG_ADDRESST:'rWRONG_ADDRESS',cITEM_PROBLEMT:'rITEM_PROBLEM',bankNext:'bankNext',passJob:'pass',backWa:'backWa',introTitle:'introTitle',intro1:'intro1',intro2:'intro2',intro3:'intro3',introOk:'introOk',acceptJob:'accept',arrived:'imHere',pickup:'havePicked',atGate:'atGate',delivered:'confirm',resume:'resume',problem:'problem',payTitle:'payTitle',payHelp:'payHelp',payee:'payee',helpTitle:'help',helpLinkT:'helpLink',footer:'footer',mapNote:'mapsNote',mapsT:'startMaps',idTypeL:'idType',identifierL:'identifier',selfieL:'selfie',bankL:'bank',accountL:'account'};
function staticText(){for(const id in ST){const el=$(id);if(el)el.textContent=t(ST[id]);}$('note').placeholder=t('notePh');$('cantOther').placeholder=t('notePh');chips();}
const esc=v=>String(v==null?'':v).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'})[c]);
const TAGS={act:['#EBF1FC','#1D3B75'],ok:['#EEFDF3','#005833'],idle:['#F2F3F2','#6D716D'],warn:['#FFF4DB','#7A4B00']};
function chips(){for(const l of LANGS){const b=$('lang'+l);b.className=l===lang?'on':'';b.ariaPressed=String(l===lang);}}
for(const l of LANGS)$('lang'+l).onclick=()=>{lang=l;try{store&&store.setItem('cleerRiderLang',lang);}catch(e){}chips();staticText();if(current){render(current);showPayment(current.payment);}};
// A phone link with its words in a child span, so the icon beside them stays.
function tel(id,phone,text){const el=$(id);el.hidden=!phone;if(phone)el.href='tel:'+phone;$(id+'T').textContent=text;el.ariaLabel=text;}
function render(d){
 const lock=location.search.indexOf('view=lock')>=0;show('job',!lock&&!bankView&&!d.declined);show('lock',lock);show('passJob',!!d.canPass);if(d.declined)message.textContent=t('passed');
 const s=(d.pickup&&d.pickup.name)||t('seller'),b=(d.buyer&&d.buyer.name)||t('buyer'),p=d.payment;
 const bk=d.status==='BOOKED',onway=['PICKED_UP','IN_TRANSIT','OUT_FOR_DELIVERY'].includes(d.status),ret=d.status==='RETURNING'||d.status==='RETURNED',finished=!!d.done||d.status==='RETURNED';
 // A new job waits on the rider's yes (to the job, and to the fee when there is one); then, while the fee is unpaid, on the payer.
 const fresh=(bk&&!d.accepted)||(d.status==='CREATED'&&!!p&&!p.accepted),wait=d.status==='CREATED'&&!!p&&!!p.accepted;
 if(!onway)cant=false;const hold=onway&&cant;
 // Five steps in the order the rider does them (CEO, 21 Dec 2026): accept, go to the seller, collect, take it to the
 // buyer, hand it over. Taking it back is its own path, shown on its own line, never as one of the five.
 const back=d.status==='RETURNING';
 const sk=d.status==='RETURNED'?-1:d.done?5:fresh||wait?0:bk?(d.arrived?2:1):back?-1:onway?(d.atDoor||hold?4:3):d.status==='ISSUE'?(d.step>=2?3:1):-1;
 const labels=[t('sAccept'),t('sGo'),t('sCollect'),t('sDeliver'),t('sHand')];
 show('stepBox',(sk>=0||back)&&!lock);show('steps',sk>=0);$('steps').innerHTML=sk<0?'':labels.map((l,i)=>'<div class="'+(i<sk?'on':i===sk?'now':'')+'"><i></i><span>'+esc(l)+'</span></div>').join('');
 let tag,kind='act',head='',body='';
 if(wait){tag=t('tWait');kind='warn';head=t('waitFee');body=t('waitBody');}
 else if(fresh){tag=t('tNew');head=t('newJob');body=t('newJobBody',{s});}
 else if(bk&&!d.arrived){tag=t('tGo');head=t('headTo',{s});body=t('goBody',{s});}
 else if(bk){tag=t('tCode');head=t('pickAsk',{s});body=t('pickBody',{s});}
 else if(hold){tag=t('tHold');kind='warn';head=t('notDelivered');body=t('cantBody');}
 else if(onway&&!d.atDoor){tag=t('tDeliver');head=t('toBuyer',{b});body=t('toBuyerBody',{b});}
 else if(onway){tag=t('tDoor');head=t('doorHead',{b});body=t('doorTip',{b});}
 else if(d.status==='RETURNING'){tag=t('tHold');kind='warn';head=t('returning');body=t('returningBody',{b,s});}
 else if(d.status==='ISSUE'){tag=t('tHold');kind='warn';head=t('issue');body=t('issueBody',{s});}
 else if(d.status==='RETURNED'){tag=t('tDone');kind='ok';head=t('returned');body=t('returnedBody');}
 else if(d.done){tag=t('tDone');kind='ok';head=t('delivered');body=t('deliveredBody')+(p&&p.bankDue?' '+t('addBankBody'):'');}
 else {tag=t('tClosed');kind='idle';head=t('closed');}
 $('stepLine').textContent=back?t('returnLine',{s}):sk>=5?t('allDone'):t('stepOf',{n:sk+1})+' · '+tag;
 $('tag').textContent=tag;$('tag').style.background=TAGS[kind][0];$('tag').style.color=TAGS[kind][1];$('title').textContent=head;$('body').textContent=body;
 show('secured',bk&&!!p&&['FUNDED','IN_PROGRESS'].includes(p.status)&&!lock);$('secured').textContent=t('secured');
 $('jobTip').textContent=fresh?t('acceptHint'):wait?t('waitNote'):'';show('jobTip',(fresh||wait)&&!lock);
 // Where to go next, with directions: to the seller, to the buyer, or back to the seller.
 let nav=null;
 if(fresh||wait||bk)nav={to:t('toPickup',{s}),who:d.pickup||{},n:s,ask:true};
 else if(onway)nav={to:t('toB',{b}),who:d.buyer||{},n:b,askDrop:true};
 else if(back)nav={to:t('backTo',{s}),who:d.pickup||{},n:s,ask:true};
 show('whoBox',!!nav&&!lock);
 if(nav){const who=nav.who;$('whoName').textContent=nav.to;$('whoAddr').textContent=who.address||(nav.ask?t('askWhere',{s}):nav.askDrop?t('askDrop',{s}):'');
  const dest=typeof who.lat==='number'&&typeof who.lng==='number'?who.lat+','+who.lng:who.address;
  $('maps').hidden=!dest;if(dest)$('maps').href='https://www.google.com/maps/dir/?api=1&travelmode=driving&destination='+encodeURIComponent(dest);show('mapNote',!!dest);
  // With no buyer address the rider calls the buyer if there is a number, else the seller who sent them.
  const ph=who.phone||(nav.askDrop&&!who.address?(d.pickup||{}).phone:null),pn=who.phone?nav.n:s;
  tel('callWho',ph,t('call',{n:pn}));$('callWho').className=dest?'call sq':'call wide';}
 // The job at a glance: what the rider needs to decide (a new job) or to find the place (on the way).
 const rows=[],pk=d.pickup||{},by=d.buyer||{},far=typeof d.dropKm==='number'?t('km',{k:d.dropKm}):'';
 const masked=ph=>{const v=String(ph||'');return v.length>8?v.slice(0,4)+' ••• '+v.slice(-4):v;};
 if((fresh||bk)&&!nav)rows.push([t('rPickup'),pk.address?(fresh?s+' · ':'')+pk.address:s]);
 if(fresh&&(d.dropArea||far))rows.push([t('rDrop'),[d.dropArea,far].filter(Boolean).join(' · ')]);
 if(onway&&!hold&&by.address&&!nav)rows.push([t('rTo'),by.address]);
 if(onway&&!hold&&!d.atDoor&&by.name)rows.push([t('rPerson'),[by.name,masked(by.phone)].filter(Boolean).join(' · ')]);
 if(d.item&&(fresh||bk||finished))rows.push([t('rItem'),d.item]);
 if(fresh)rows.push([t('rGet'),p?t('feeSafe',{f:naira(p.amount)}):t('payDirect',{s})]);
 $('jobTable').innerHTML=rows.map(r=>'<div class="jr"><span>'+esc(r[0])+'</span><b>'+esc(r[1])+'</b></div>').join('');show('jobTable',!lock&&rows.length>0);
 // Someone to call when there is no directions card: the seller at pickup, the buyer at the door.
 const contact=nav||finished||hold?null:bk||fresh?{n:s,ph:pk.phone}:onway&&d.atDoor?{n:b,ph:by.phone}:null;
 tel('callContact',contact&&contact.ph,contact?t('call',{n:contact.n}):'');
 const may=d.canAct||!!d.canPass;
 show('acceptRow',fresh&&may&&!lock);show('acceptCheck',false);if(p)$('acceptText').textContent=t('acceptFee',{f:naira(p.amount)});$('acceptJob').textContent=p&&!p.accepted?t('acceptFor',{f:naira(p.amount)}):t('accept');
 show('waitRow',wait&&!lock);
 show('arriveRow',bk&&d.accepted&&!d.arrived&&d.canAct);show('pickRow',bk&&d.accepted&&d.arrived&&d.canAct);
 show('locRow',onway&&!hold&&d.canAct&&!lock);
 show('gateRow',onway&&!hold&&!d.atDoor&&d.canAct);show('doorRow',onway&&!hold&&d.atDoor&&d.canAct);show('cantDeliver',onway&&!hold&&d.canAct&&!lock);
 const mv=d.move;show('moveBox',!!mv&&(onway||bk)&&!hold&&d.canAct&&!lock);if(mv){$('moveNote').textContent=t(mv.state==='MOVED'?'moveDone':'moveWait',{k:mv.km!=null?t('moveKm',{k:mv.km}):mv.area?t('moveIn',{a:mv.area}):'',f:naira(mv.extra||0)});$('noMove').textContent=t('noMove');}
 show('cantBox',hold&&d.canAct);const doorAt=d.atDoorAt?Date.parse(d.atDoorAt):0,doorOpen=!!doorAt&&Date.now()>=doorAt+(d.doorWaitMs||0);$('cUNREACHABLE').disabled=!doorOpen;show('doorWait',hold&&!doorOpen);$('doorWait').textContent=doorAt?t('doorWaitAt',{t:clock(doorAt+(d.doorWaitMs||0))}):t('doorFirst');$('cantNote').textContent=t('cantNote',{b,s});
 const tries=typeof d.attemptsLeft==='number'?d.attemptsLeft:1;show('returnRow',d.status==='RETURNING'&&d.canAct&&tries>0);show('lastTry',d.status==='RETURNING'&&d.canAct&&tries<=0);$('lastTry').textContent=t('lastTry');const x=d.extra,na=d.newAddress;$('resume').textContent=x&&x.state==='PAID'?t('goPaid',{f:naira(x.amount)}):na?t('goNew'):t('resume');show('newAddr',d.status==='RETURNING'&&!!na);$('newAddr').textContent=na?t('newAddr',{a:na.area||'',k:na.km!=null?t('newKm',{k:na.km}):''}):'';show('extraWait',d.status==='RETURNING'&&!!x&&x.state==='AWAITING');$('extraWait').textContent=x?t('extraWait',{f:naira(x.amount)}):'';const sellerAt=d.atSellerAt?Date.parse(d.atSellerAt):0,sellerOpen=sellerAt&&Date.now()>=sellerAt+(d.returnCodeWaitMs||0);show('sellerRow',d.status==='RETURNING'&&d.canAct);show('atSellerBtn',!sellerAt);show('noSellerBtn',!!sellerOpen);$('sellerWait').textContent=sellerAt&&!sellerOpen?t('sellerWait',{t:clock(sellerAt+(d.returnCodeWaitMs||0))}):'';show('sellerWait',!!sellerAt&&!sellerOpen);show('backRow',d.status==='RETURNING'&&d.canAct);$('backAsk').textContent=t('backAsk',{s});
 show('help',d.canAct&&!lock);show('beforeRow',d.canAct&&!lock&&d.status==='BOOKED'&&!!d.accepted);show('helpLink',d.canAct);tel('callSeller',d.pickup&&d.pickup.phone&&!bk&&d.status!=='RETURNING'?d.pickup.phone:null,t('call',{n:s}));
 if(!onway||!d.canAct)stop();
 if(lock){$('clock').textContent=new Date().toLocaleString('en-NG',{weekday:'long',day:'numeric',month:'long',hour:'2-digit',minute:'2-digit'});$('lockStep').textContent=head;}
 status.textContent=d.ref?('Job '+d.ref):'';
}
$('selfie').onchange=()=>{$('selfieL').textContent=t('selfie')+' ✓';};
$('helpLink').onclick=()=>{const h=$('help');if(h&&h.scrollIntoView)h.scrollIntoView({behavior:'smooth'});};
function controls(){for(const id of ['noMove','atSellerBtn','noSellerBtn','returned','arrived','pickup','atGate','delivered','resume','problem','pSeller','pCantGo','cantDeliver','reportCant','checkAgain','shareLoc','payee','passJob'])$(id).disabled=busy;if(current&&current.payment&&current.payment.bankDue&&nameOk!==$('bank').value+':'+$('account').value)$('payee').disabled=true;const p=current&&current.payment,feeAsk=!!p&&!p.accepted;$('acceptJob').disabled=busy||!(current&&(current.canAct||current.canPass)&&(current.status==='BOOKED'&&!current.accepted||current.status==='CREATED'&&feeAsk));}
async function post(action,extra={}){const r=await fetch(location.pathname,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({riderToken:token,action,...extra})});const d=await r.json();if(!r.ok)throw Object.assign(new Error(d.message||'Request failed'),{refused:true});return d;}
// A tap made with no network is kept and sent when the phone is back online, instead of showing an error.
function queued(){try{return JSON.parse((store&&store.getItem('cleerRiderQueue'))||'[]');}catch(e){return [];}}
function setQueue(q){try{store&&store.setItem('cleerRiderQueue',JSON.stringify(q));}catch(e){}show('offline',q.length>0);$('offline').textContent=t('offline');}
async function flush(){const q=queued();if(!q.length)return;try{for(const it of q){await post(it.action,it.extra);q.shift();}}catch(e){if(e.refused)q.shift();}setQueue(q);}
function showPayment(p){const bank=!!p&&(!!p.bankDue||bankView&&!!p.needsBank);
// While the fee waits to be paid or is held, the job card says it all. The fee card is for the bank, and for how the fee ends.
show('pay',!!p&&(bank||bankView||!['AWAITING_RECIPIENT','AWAITING_FUNDING','FUNDED','IN_PROGRESS'].includes(p.status)));if(!p)return;
const where=p.bankLast4?' · '+t('paidTo',{n:p.bankName||t('bank'),l:p.bankLast4}):'';
$('payTitle').textContent=bankView&&bank?t('addYourBank'):t('payTitle');
$('payStatus').textContent=bankView&&bank?t('forJob',{r:(current&&current.ref)||'',f:naira(p.amount)}):naira(p.amount)+(bank?'':' · '+(t('pay_'+p.status)||p.status))+where;
show('payForm',bank);show('bankFields',bank);show('idFields',bank&&p.needsIdentity);show('bankNext',bank);
$('payHelp').textContent=bankView?t('bankShow'):t('bankHelp');$('payee').textContent=bankView?t('sendMy',{f:naira(p.amount)}):t('addBank',{f:naira(p.amount)});
if(bank&&!banksLoaded){banksLoaded=true;post('banks').then(d=>{const sel=$('bank');sel.innerHTML='';const o0=document.createElement('option');o0.value='';o0.textContent=t('bank');sel.appendChild(o0);for(const b of d.banks){const o=document.createElement('option');o.value=b.code;o.textContent=b.name;sel.appendChild(o);}}).catch(e=>{banksLoaded=false;message.textContent=e.message;});}}
let passedOn=false;
async function send(action,extra={}){if(busy)return;busy=true;controls();try{const d=await post(action,extra);if(action==='get'){current=d;render(d);showPayment(d.payment);const snap=JSON.stringify(d);quiet=snap===lastSnap?quiet+1:0;lastSnap=snap;if(!d.canAct)stop();}else{message.textContent=d.message||'';}return d;}
catch(e){if(!e.refused){if(action!=='get'&&action!=='location'){const q=queued();q.push({action,extra});setQueue(q);}else show('offline',true),$('offline').textContent=t('offline');}else message.textContent=e.message;}
finally{busy=false;controls();if(action!=='get'&&action!=='location'&&action!=='decline')Promise.resolve().then(()=>send('get'));}}
$('acceptJob').onclick=async()=>{const p=current&&current.payment;if(p&&!p.accepted)return send('acceptFee',{acceptFee:true});return send('accept');};
$('acceptFee').onchange=()=>controls();$('checkAgain').onclick=()=>send('get');$('passJob').onclick=async()=>{const d=await send('decline');if(d&&d.ok){passedOn=true;stop();message.textContent=t('passed');show('job',false);show('pay',false);show('help',false);show('helpLink',false);}};
// The account name is shown before anything is saved, so the rider can check it is their own account.
async function lookName(){const key=$('bank').value+':'+$('account').value;nameOk='';show('acctName',false);controls();if(!$('bank').value||!/^\\d{10}$/.test($('account').value))return;try{const d=await post('bankName',{bankCode:$('bank').value,accountNumber:$('account').value});if(key!==$('bank').value+':'+$('account').value)return;$('acctName').textContent=t('acctName',{n:d.accountName})+' '+t('acctCheck');show('acctName',true);nameOk=key;}catch(e){message.textContent=e.message;}controls();}
$('account').oninput=lookName;$('bank').onchange=lookName;$('arrived').onclick=()=>send('arrived');$('pickup').onclick=()=>send('pickup',{code:$('pcode').value});$('returned').onclick=()=>send('returned',{code:$('rcode').value});const here=()=>new Promise(res=>{if(!navigator.geolocation)return res({});navigator.geolocation.getCurrentPosition(p=>res({lat:p.coords.latitude,lng:p.coords.longitude}),()=>res({}),{enableHighAccuracy:true,timeout:15000,maximumAge:60000});});const clock=ms=>new Date(ms).toLocaleTimeString('en-NG',{hour:'numeric',minute:'2-digit'});$('noMove').onclick=async()=>{await send('noNewAddress');send('get');};$('atSellerBtn').onclick=async()=>{await send('atSeller',await here());send('get');};$('noSellerBtn').onclick=async()=>{await send('noSellerReturn',await here());send('get');};
$('atGate').onclick=()=>send('atGate');
$('maps').onclick=()=>{if(current&&current.status==='PICKED_UP')send('onway');};
$('delivered').onclick=()=>send('delivered',{code:$('code').value});$('resume').onclick=()=>send('resume');
const WHY=['UNREACHABLE','REFUSED','WRONG_ADDRESS','ITEM_PROBLEM'];
$('cantDeliver').onclick=()=>{cant=true;if(current)render(current);};$('cantBack').onclick=()=>{cant=false;if(current)render(current);};
$('reportCant').onclick=async()=>{const r=WHY.find(w=>$('c'+w).checked),note=$('cantOther').value.trim();if(!r&&!note){message.textContent=t('chooseWhy');return;}const d=r?await send('couldntDeliver',{reason:r}):await send('problem',{note});if(d){cant=false;for(const w of WHY)$('c'+w).checked=false;$('cantOther').value='';}};
$('problem').onclick=()=>send('problem',{note:$('note').value});$('pSeller').onclick=()=>send('problem',{note:'SELLER_NOT_READY'});$('pCantGo').onclick=()=>send('problem',{note:'RIDER_CANT_GO'});
$('introOk').onclick=()=>{try{store&&store.setItem('cleerRiderIntro','1');}catch(e){}show('intro',false);};
async function selfieJpeg(file){const img=await createImageBitmap(file);const scale=Math.min(1,720/Math.max(img.width,img.height));const c=document.createElement('canvas');c.width=Math.round(img.width*scale);c.height=Math.round(img.height*scale);c.getContext('2d').drawImage(img,0,0,c.width,c.height);return c.toDataURL('image/jpeg',0.82).split(',')[1];}
$('payee').onclick=async()=>{const p=current&&current.payment;if(!p||!(p.bankDue||bankView&&p.needsBank))return;if(!$('bank').value||!/^\\d{10}$/.test($('account').value)){message.textContent='Choose your bank and enter your 10-digit account number.';return;}const extra={acceptFee:true,bankCode:$('bank').value,accountNumber:$('account').value};if(p.needsIdentity){const f=$('selfie').files[0];if(!/^\\d{11}$/.test($('identifier').value)||!f){message.textContent='Enter your 11-digit NIN or BVN and take a selfie.';return;}try{extra.selfie=await selfieJpeg(f);}catch(e){message.textContent='That photo could not be read. Take another selfie.';return;}extra.idType=$('idType').value;extra.identifier=$('identifier').value;}if(await send('payee',extra)){const paying=['READY_FOR_RELEASE','PROCESSING_RELEASE'].includes(p.status),done=!!(current&&current.done);await send('get');message.textContent=t(paying?'sentWay':done?'bankSoon':'bankSaved',{f:naira(p.amount)});}};
// Location: kept on while Google Maps is open (only stopped when the page is closed), sent at most every 15 seconds.
function sharing(on){$('shareLoc').className=on?'sw on':'sw';$('shareLoc').ariaChecked=String(on);}
function stop(){if(watch!==null)navigator.geolocation.clearWatch(watch);watch=null;sharing(false);}
$('shareLoc').onclick=()=>{if(watch!==null)return stop();if(!navigator.geolocation)return;watch=navigator.geolocation.watchPosition(p=>{if(Date.now()-last<15000||busy)return;last=Date.now();send('location',{lat:p.coords.latitude,lng:p.coords.longitude,accuracyM:p.coords.accuracy});},()=>stop(),{enableHighAccuracy:true,maximumAge:10000});sharing(true);};
// Checks for changes every 15 seconds, slowing to a minute when nothing changes, to save data.
setInterval(()=>{if(passedOn||document.hidden||busy||!$('payForm').hidden||Date.now()<nextPoll)return;nextPoll=Date.now()+(quiet>=3?60000:15000);flush().then(()=>send('get'));},5000);
window.addEventListener('online',()=>flush().then(()=>send('get')));window.addEventListener('pagehide',stop);window.addEventListener('pageshow',()=>{if(!document.hidden)send('get');});
staticText();status.textContent=t('loading');if(!(store&&store.getItem('cleerRiderIntro')))show('intro',true);if(!token){message.textContent='This link is not complete. Open the full link from your SMS or WhatsApp message.';}else{setQueue(queued());flush().then(()=>send('get'));}
</script></body></html>` };
}
