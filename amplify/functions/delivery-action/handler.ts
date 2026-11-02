import { listAll } from '../shared/list-all';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { Logger } from '@aws-lambda-powertools/logger';
import { env } from '$amplify/env/delivery-action';
import type { Schema } from '../../data/resource';
import { caller, fail, isBuyer, isSeller, isParticipant } from '../shared/auth.utils';
import { appendDeliveryEvent, sixDigitCode, riderRef } from '../shared/proof-chain';
import { checkHandoverCode, setHandoverCode } from '../shared/handover-code';
import { moveAgreement } from '../shared/agreement-state';
import { startInspection } from '../shared/inspection';
import { enabledCouriers, courierByName } from '../shared/providers/courier-provider';
import { getMessaging } from '../shared/providers/messaging-provider';
import { createActivityRecord } from '../shared/activity.utils';
import { randomBytes } from 'node:crypto';
import { sha256 } from '../shared/proof-chain';

const logger = new Logger({ serviceName: 'delivery-action' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const CODE_TTL_DAYS = 14;
const ACTIVE = new Set(['CREATED', 'BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'AT_PARK', 'OUT_FOR_DELIVERY', 'DELIVERED', 'ISSUE']);

type Ctx = { sub: string; agreement: any; shipment: any | null; p: any };

/**
 * deliveryAction(agreementId, action, payload) — the only write path for Shipment/DeliveryEvent from the app.
 * Returns { shipment, events?, quotes?, handoverCode? } as JSON.
 */
export const handler: Schema['deliveryAction']['functionHandler'] = async (event) => {
  const { sub } = caller(event);
  const { agreementId, action } = event.arguments;
  const p = typeof event.arguments.payload === 'string' ? JSON.parse(event.arguments.payload) : (event.arguments.payload ?? {});
  const { data: agreement } = await client.models.Agreement.get({ id: agreementId });
  if (!agreement || !isParticipant(agreement, sub)) fail('NOT_FOUND');
  if (!['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'DISPUTED'].includes(agreement.status!) && action !== 'get') fail('NOT_FUNDED', 'Delivery starts after the buyer funds escrow.');
  // While a dispute is open, delivery can be reported on but can't move the agreement towards release.
  if (agreement.status === 'DISPUTED' && !['get', 'reportIssue'].includes(action)) fail('DISPUTED', 'This agreement is in dispute.');

  const shipment = agreement.activeShipmentId ? (await client.models.Shipment.get({ id: agreement.activeShipmentId })).data : null;
  const ctx: Ctx = { sub, agreement, shipment, p };
  const fn = ACTIONS[action];
  if (!fn) fail('UNKNOWN_ACTION');
  const out = await fn(ctx);
  logger.info('delivery action', { action, agreementId, sub });
  return JSON.stringify(out);
};

const seller = (c: Ctx) => { if (!isSeller(c.agreement, c.sub)) fail('FORBIDDEN', 'Only the seller can do this.'); };
const buyer = (c: Ctx) => { if (!isBuyer(c.agreement, c.sub)) fail('FORBIDDEN', 'Only the buyer can do this.'); };
const needShipment = (c: Ctx) => { if (!c.shipment || !ACTIVE.has(c.shipment.status)) fail('NO_SHIPMENT'); return c.shipment; };
const assertMedia = (keys: string[] | undefined) => { for (const k of keys ?? []) if (!k.startsWith('deliveries/')) fail('INVALID_MEDIA_KEY'); };

async function createShipment(c: Ctx, method: 'COURIER' | 'RIDER' | 'BUS' | 'MEETUP', extra: Record<string, any>) {
  if (c.shipment && ACTIVE.has(c.shipment.status) && c.shipment.status !== 'CREATED') fail('SHIPMENT_EXISTS', 'Cancel the current delivery first.');
  const code = sixDigitCode();
  const { data: s, errors } = await client.models.Shipment.create({
    agreementId: c.agreement.id, sellerId: c.agreement.recipientId, buyerId: c.agreement.senderId, method, status: 'CREATED',
    handoverCodeExpiresAt: new Date(Date.now() + CODE_TTL_DAYS * 86_400_000).toISOString(),
    participants: c.agreement.participants, createdAt: new Date().toISOString(), ...extra,
  });
  if (errors?.length || !s) fail('CREATE_FAILED', errors?.[0]?.message);
  await setHandoverCode(client, s!.id, code, env.HANDOVER_CODE_KEY);
  if (!(await moveAgreement(client, c.agreement, 'IN_PROGRESS', { deliveryMethod: method, activeShipmentId: s.id }, c.sub))) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
  // Buyer gets the handover code by push + SMS. The seller never sees it in the app.
  const { data: b } = await client.models.User.get({ id: c.agreement.senderId });
  if (b) await getMessaging().sendSms(b.phoneNumber, `Cleer: your handover code for "${c.agreement.description}" is ${code}. Only give it to the rider/seller AFTER you have checked the item.`);
  return { s, code };
}

const ACTIONS: Record<string, (c: Ctx) => Promise<any>> = {
  async get(c) {
    if (!c.shipment) return { shipment: null, events: [] };
    const events = await listAll<any>(nextToken => client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: c.shipment.id }, { sortDirection: 'ASC', nextToken }));
    return { shipment: c.shipment, events };
  },

  // ---------- COURIER ----------
  async quotes(c) {
    seller(c);
    const { pickup, dropoff, weightKg = 1 } = c.p;
    const results = await Promise.allSettled(enabledCouriers().map(cp => cp.quote(pickup, dropoff, weightKg, c.agreement.amount)));
    const quotes = results.flatMap(r => r.status === 'fulfilled' ? r.value : []).sort((a, b) => a.price - b.price);
    return { quotes, unavailable: results.filter(r => r.status === 'rejected').length };
  },
  async bookCourier(c) {
    seller(c);
    const { provider, quoteId, pickup, dropoff, price } = c.p;
    const cp = courierByName(provider);
    const bk = await cp.book(quoteId, pickup, dropoff, { agreementId: c.agreement.id, description: c.agreement.description });
    const { s } = await createShipment(c, 'COURIER', { provider, providerRef: bk.providerRef, trackingUrl: bk.trackingUrl, eta: bk.eta, quotedPrice: price, pickup, dropoff, status: 'BOOKED' });
    await appendDeliveryEvent(client, s, { type: 'BOOKED', source: 'COURIER_API', actorId: c.sub, note: `${provider} · ${bk.providerRef}` });
    await notifyBuyer(c, 'Courier booked', `${provider} will pick up your item. Track it live in the app.`);
    return { shipment: s };
  },

  // ---------- RIDER (basic phone, USSD/SMS/voice) ----------
  async assignRider(c) {
    seller(c);
    const phone = String(c.p.phone ?? '').replace(/\s/g, '');
    if (!/^\+?\d{10,14}$/.test(phone)) fail('INVALID_PHONE');
    const ref = riderRef();
    const riderPhone = phone.startsWith('+') ? phone : `+234${phone.replace(/^0/, '')}`;
    const { s } = await createShipment(c, 'RIDER', { riderName: c.p.name, riderPhone, riderRef: ref, dropoff: c.p.dropoff, status: 'BOOKED' });
    await appendDeliveryEvent(client, s, { type: 'RIDER_ASSIGNED', source: 'SELLER_APP', actorId: c.sub, note: `${c.p.name} ${riderPhone.slice(0, 7)}***` });
    const m = getMessaging();
    const token = randomBytes(32).toString('base64url');
    const access = await client.models.RiderAccess.create({ id: sha256(token), shipmentId: s.id, phone: riderPhone, expiresAt: new Date(Date.now() + 48 * 3_600_000).toISOString() });
    if (access.errors?.length || !access.data) fail('LINK_FAILED');
    const link = process.env.RIDER_GATEWAY_URL ? `${process.env.RIDER_GATEWAY_URL}#${token}` : '';
    await m.sendSms(riderPhone, `Cleer delivery ${ref}. ${link ? `Open ${link} to update delivery and share location, or ` : ''}dial ${process.env.USSD_CODE ?? '*347*123#'} or reply by SMS:\nPICKUP ${ref}\nDELIVERED ${ref} <buyer code>\nPROBLEM ${ref} <note>`);
    await notifyBuyer(c, 'Rider assigned', `${c.p.name} is bringing your item. Check it before you share your handover code.`);
    return { shipment: s };
  },
  async callRider(c) {
    seller(c); const s = needShipment(c);
    await getMessaging().callWithMessage(s.riderPhone, `This is Cleer. For delivery ${s.riderRef.split('').join(' ')}, press 1 when picked up, 2 when on the way, or 3 when delivered.`);
    return { ok: true };
  },

  // ---------- BUS / PARK ----------
  async registerBus(c) {
    seller(c);
    const { busCompany, originPark, destinationPark, waybillNumber, waybillPhotoKey, packingPhotoKeys = [], packingVideoKey } = c.p;
    if (!busCompany || !destinationPark || !waybillNumber || !waybillPhotoKey) fail('MISSING_FIELDS', 'Bus company, destination park, waybill number and a waybill photo are required.');
    if (!packingPhotoKeys.length) fail('PACKING_PHOTOS_REQUIRED', 'Add at least one photo of the sealed package.');
    assertMedia([waybillPhotoKey, ...packingPhotoKeys, ...(packingVideoKey ? [packingVideoKey] : [])]);
    const { s } = await createShipment(c, 'BUS', { busCompany, originPark, destinationPark, waybillNumber, packingVideoKey, status: 'IN_TRANSIT' });
    await appendDeliveryEvent(client, s, { type: 'PACKING_PHOTO', source: 'SELLER_APP', actorId: c.sub, mediaKeys: packingPhotoKeys, lat: c.p.lat, lng: c.p.lng });
    // Packing video is best practice, not required. When present it's the seller's strongest proof against late claims.
    if (packingVideoKey) await appendDeliveryEvent(client, s, { type: 'PACKING_VIDEO', source: 'SELLER_APP', actorId: c.sub, mediaKeys: [packingVideoKey] });
    await appendDeliveryEvent(client, s, { type: 'WAYBILL', source: 'SELLER_APP', actorId: c.sub, note: `${busCompany} · ${waybillNumber}`, mediaKeys: [waybillPhotoKey] });
    await appendDeliveryEvent(client, s, { type: 'DEPARTED', source: 'SELLER_APP', actorId: c.sub, note: `${originPark ?? ''} → ${destinationPark}` });
    await notifyBuyer(c, 'Sent by bus', `${busCompany} waybill ${waybillNumber} to ${destinationPark}. Check the package at the park before you confirm.`);
    return { shipment: s };
  },
  async busArrived(c) {
    buyer(c); const s = needShipment(c);
    await client.models.Shipment.update({ id: s.id, status: 'AT_PARK' });
    await appendDeliveryEvent(client, s, { type: 'AT_PARK', source: 'BUYER_APP', actorId: c.sub, lat: c.p.lat, lng: c.p.lng, mediaKeys: c.p.photoKeys });
    return { ok: true };
  },

  // ---------- MEETUP ----------
  async setMeetup(c) {
    buyer(c); // the handover code releases money straight away at a meetup, so the buyer alone chooses this method
    const { place, at } = c.p;
    if (!place?.name || !at) fail('MISSING_FIELDS');
    let s = c.shipment;
    if (!s || !ACTIVE.has(s.status)) s = (await createShipment(c, 'MEETUP', { meetupPlace: place, meetupAt: at, status: 'BOOKED' })).s;
    else await client.models.Shipment.update({ id: s.id, meetupPlace: place, meetupAt: at });
    await appendDeliveryEvent(client, s, { type: 'MEETUP_SET', source: isSeller(c.agreement, c.sub) ? 'SELLER_APP' : 'BUYER_APP', actorId: c.sub, note: `${place.name} · ${at}`, lat: place.lat, lng: place.lng });
    return { shipment: s };
  },
  async meetupCheckin(c) {
    const s = needShipment(c);
    await appendDeliveryEvent(client, s, { type: 'MEETUP_CHECKIN', source: isSeller(c.agreement, c.sub) ? 'SELLER_APP' : 'BUYER_APP', actorId: c.sub, lat: c.p.lat, lng: c.p.lng, accuracyM: c.p.accuracyM });
    return { ok: true };
  },
  async meetupChecklist(c) {
    buyer(c); const s = needShipment(c);
    await appendDeliveryEvent(client, s, { type: 'MEETUP_CHECKLIST', source: 'BUYER_APP', actorId: c.sub, note: (c.p.items ?? []).join(', '), mediaKeys: c.p.photoKeys });
    return { ok: true };
  },

  // ---------- HANDOVER ----------
  async markPickedUp(c) {
    seller(c); const s = needShipment(c);
    await client.models.Shipment.update({ id: s.id, status: 'PICKED_UP' });
    await appendDeliveryEvent(client, s, { type: 'PICKED_UP', source: 'SELLER_APP', actorId: c.sub, mediaKeys: c.p.photoKeys, lat: c.p.lat, lng: c.p.lng });
    return { ok: true };
  },
  /** Seller/rider enters the buyer's code at handover → DELIVERED + auto-release timer. */
  async confirmCode(c) {
    seller(c); const s = needShipment(c);
    if (s.handoverCodeExpiresAt && s.handoverCodeExpiresAt < new Date().toISOString()) fail('CODE_EXPIRED');
    const result = await checkHandoverCode(client, s, String(c.p.code ?? ''), env.HANDOVER_CODE_KEY);
    if (result === 'LOCKED') fail('CODE_LOCKED', 'Too many wrong codes. Ask the buyer to send a new one.');
    if (result === 'WRONG') {
      await appendDeliveryEvent(client, s, { type: 'ISSUE', source: 'SELLER_APP', actorId: c.sub, note: 'Wrong handover code entered' });
      fail('WRONG_CODE', 'That code is not correct.');
    }
    return markDelivered(c, s, 'SELLER_APP', c.p);
  },
  async buyerConfirm(c) {
    buyer(c); const s = needShipment(c);
    const now = new Date().toISOString();
    await client.models.Shipment.update({ id: s.id, status: 'CONFIRMED', confirmedAt: now, ...(s.deliveredAt ? {} : { deliveredAt: now }) });
    await appendDeliveryEvent(client, s, { type: 'BUYER_CONFIRMED', source: 'BUYER_APP', actorId: c.sub, mediaKeys: c.p.photoKeys });
    if (!(await moveAgreement(client, c.agreement, 'READY_FOR_RELEASE', { releaseEligibleAt: now, autoReleaseBlocked: false }, c.sub))) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
    return { ok: true };
  },
  /** Either side. Blocks auto-release until an admin reviews the proof. */
  async reportIssue(c) {
    const s = needShipment(c);
    assertMedia(c.p.photoKeys);
    await client.models.Shipment.update({ id: s.id, status: 'ISSUE' });
    await appendDeliveryEvent(client, s, { type: 'ISSUE', source: isSeller(c.agreement, c.sub) ? 'SELLER_APP' : 'BUYER_APP', actorId: c.sub, note: c.p.note, mediaKeys: c.p.photoKeys });
    await client.models.Agreement.update({ id: c.agreement.id, autoReleaseBlocked: true, autoReleaseBlockReason: 'DELIVERY_ISSUE', lastUpdatedBy: c.sub });
    return { ok: true };
  },
  async cancel(c) {
    seller(c); const s = needShipment(c);
    if (['DELIVERED', 'CONFIRMED'].includes(s.status)) fail('TOO_LATE');
    if (s.method === 'COURIER' && s.providerRef) await courierByName(s.provider).cancel(s.providerRef).catch(e => logger.warn('courier cancel failed', { e }));
    await client.models.Shipment.update({ id: s.id, status: 'CANCELLED' });
    await appendDeliveryEvent(client, s, { type: 'CANCELLED', source: 'SELLER_APP', actorId: c.sub, note: c.p.reason });
    await client.models.Agreement.update({ id: c.agreement.id, activeShipmentId: null, lastUpdatedBy: c.sub });
    return { ok: true };
  },
  async resendCode(c) {
    buyer(c); const s = needShipment(c);
    const code = sixDigitCode();
    await setHandoverCode(client, s.id, code, env.HANDOVER_CODE_KEY);
    await client.models.Shipment.update({ id: s.id, handoverCodeHash: null, handoverCodeExpiresAt: new Date(Date.now() + CODE_TTL_DAYS * 86_400_000).toISOString() });
    return { handoverCode: code }; // shown only to the buyer
  },
};

export async function markDelivered(c: { sub: string; agreement: any }, s: any, source: string, p: any = {}) {
  const now = new Date().toISOString();
  await client.models.Shipment.update({ id: s.id, status: 'DELIVERED', deliveredAt: now });
  await appendDeliveryEvent(client, s, { type: 'CODE_CONFIRMED', source, actorId: c.sub, lat: p.lat, lng: p.lng, mediaKeys: p.photoKeys });
  // v6: window comes from shared rules (meetup = instant release, perishable 2h, Gold 12h, else 24h).
  await startInspection(client, c.agreement, c.sub, { deliveryMethod: s.method });
  return { ok: true };
}

async function notifyBuyer(c: Ctx, heading: string, text: string) {
  if (c.agreement.senderId) await createActivityRecord(client, c.agreement.senderId, 'DELIVERY', heading, text, c.agreement.id, undefined, c.agreement.description);
}
