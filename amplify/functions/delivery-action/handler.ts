import { domesticTracking, internationalTracking } from '../shared/international-tracking';
import { reserveDeliverySlot, bookingReview } from '../shared/delivery-booking';
import { cleanPlace, signQuote, verifyQuote } from '../shared/courier-quote';
import { holdRelease } from '../shared/dispute-holds';
import { createRiderFee, riderPayee, riderFeeFunded, bookFundedRiderShipment, endRiderFee } from '../shared/rider-payments';
import { assertOwnUploads } from '../shared/upload-ownership';
import { checkAtDoor, MEETUP_RADIUS_M } from '../shared/door-check';
import { activeStaff, STAFF_DELIVERY_ACTIONS } from '../shared/store-staff';
import { listAll } from '../shared/list-all';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { Logger } from '@aws-lambda-powertools/logger';
import { env } from '$amplify/env/delivery-action';
import type { Schema } from '../../data/resource';
import { caller, fail, isBuyer, isSeller, isParticipant } from '../shared/auth.utils';
import { appendDeliveryEvent, sixDigitCode, riderRef } from '../shared/proof-chain';
import { checkHandoverCode, handoverExpiry, setHandoverCode } from '../shared/handover-code';
import { moveAgreement } from '../shared/agreement-state';
import { updateAgreementIf } from '../shared/conditional-update';
import { startInspection } from '../shared/inspection';
import { enabledCouriers, courierByName } from '../shared/providers/courier-provider';
import { routeQuotes, deliveryClassOf, parseSort, unknownCapFrom, deliveryMarkupFrom } from '../shared/courier-router';
import { toKobo, fromKobo } from '../shared/money';
import { getMessaging } from '../shared/providers/messaging-provider';
import { createActivityRecord } from '../shared/activity.utils';
import { randomBytes } from 'node:crypto';
import { sha256 } from '../shared/proof-chain';

const logger = new Logger({ serviceName: 'delivery-action' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const ACTIVE = new Set(['CREATED', 'BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'AT_PARK', 'OUT_FOR_DELIVERY', 'DELIVERED', 'ISSUE']);

type Ctx = { sub: string; agreement: any; shipment: any | null; p: any; reservedShipmentId?: string };

/**
 * deliveryAction(agreementId, action, payload) — the only write path for Shipment/DeliveryEvent from the app.
 * Returns { shipment, events?, quotes?, handoverCode? } as JSON.
 */
export const handler: Schema['deliveryAction']['functionHandler'] = async (event) => {
  const { sub } = caller(event);
  const { agreementId, action } = event.arguments;
  const p = typeof event.arguments.payload === 'string' ? JSON.parse(event.arguments.payload) : (event.arguments.payload ?? {});
  const { data: agreement } = await client.models.Agreement.get({ id: agreementId });
  if (!agreement) fail('NOT_FOUND');
  // Shop staff with the Shipping role act as the seller on the shop's orders, for delivery steps only.
  let actor = sub;
  if (!isParticipant(agreement, sub)) {
    const staff = agreement!.storefrontListingId && STAFF_DELIVERY_ACTIONS.has(action) ? await shippingStaffFor(sub, agreement!) : null;
    if (!staff) fail('NOT_FOUND');
    actor = agreement!.recipientId!;
    logger.info('staff delivery action', { staffUserId: sub, ownerId: actor, action, agreementId });
  }
  if (!['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'DISPUTED'].includes(agreement.status!) && action !== 'get') fail('NOT_FUNDED', 'Delivery starts after the buyer funds escrow.');
  // While a dispute is open, delivery can be reported on but can't move the agreement towards release.
  if (agreement.status === 'DISPUTED' && !['get', 'reportIssue'].includes(action)) fail('DISPUTED', 'This agreement is in dispute.');

  const stored = agreement.activeShipmentId ? (await client.models.Shipment.get({ id: agreement.activeShipmentId })).data : null;
  // A paid rider fee moves the shipment from CREATED to BOOKED the first time anyone looks at it.
  const shipment = stored && ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(agreement.status!) ? await bookFundedRiderShipment(client, stored) : stored;
  for (const keys of [p.photoKeys, p.packingPhotoKeys]) {
    if (keys != null && !Array.isArray(keys)) fail('INVALID_MEDIA_KEY');
  }
  await assertOwnUploads(client, sub, 'deliveries', [
    ...(p.photoKeys ?? []), ...(p.packingPhotoKeys ?? []),
    ...(p.waybillPhotoKey ? [p.waybillPhotoKey] : []), ...(p.packingVideoKey ? [p.packingVideoKey] : []),
    ...(p.riderPhotoKey ? [p.riderPhotoKey] : []),
  ]);
  if (!shipment && agreement.activeShipmentId && action !== 'get') fail('BOOKING_PENDING', 'A delivery booking is pending review. Contact support before booking again.');
  const ctx: Ctx = { sub: actor, agreement, shipment, p };
  const fn = ACTIONS[action];
  if (!fn) fail('UNKNOWN_ACTION');
  // The rider can't start until their fee is secured. The buyer's own confirmation never depends on the seller's fee.
  if (shipment?.riderFeeAgreementId && ['markPickedUp','confirmCode'].includes(action) && !await riderFeeFunded(client,shipment)) fail('RIDER_FEE_UNPAID');
  if (shipment?.externalTracking && ['confirmCode', 'resendCode', 'markPickedUp', 'cancel'].includes(action)) {
    fail('EXTERNAL_SHIPMENT', 'The courier is handling this parcel. Report a problem in Cleer if the delivery details need to change.');
  }
  const out = await fn(ctx);
  logger.info('delivery action', { action, agreementId, sub });
  return JSON.stringify(out);
};

async function shippingStaffFor(staffUserId: string, agreement: any) {
  const { data: listing } = await client.models.Listing.get({ id: agreement.storefrontListingId });
  if (!listing || listing.ownerId !== agreement.recipientId) return null;
  const staff = await activeStaff(client, staffUserId, listing.storefrontId);
  return staff?.role === 'SHIPPING' ? staff : null;
}

const seller = (c: Ctx) => { if (!isSeller(c.agreement, c.sub)) fail('FORBIDDEN', 'Only the seller can do this.'); };
const buyer = (c: Ctx) => { if (!isBuyer(c.agreement, c.sub)) fail('FORBIDDEN', 'Only the buyer can do this.'); };
const needShipment = (c: Ctx) => { if (!c.shipment || !ACTIVE.has(c.shipment.status)) fail('NO_SHIPMENT'); return c.shipment; };
const assertMedia = (keys: string[] | undefined) => { for (const k of keys ?? []) if (!k.startsWith('deliveries/')) fail('INVALID_MEDIA_KEY'); };

async function createShipment(c: Ctx, method: 'COURIER' | 'RIDER' | 'BUS' | 'MEETUP', extra: Record<string, any>) {
  if (c.shipment && ACTIVE.has(c.shipment.status)) fail('SHIPMENT_EXISTS', 'Cancel the current delivery first.');
  const id = c.reservedShipmentId ?? await reserveDeliverySlot(client, c.agreement, c.sub);
  const code = sixDigitCode();
  const { data: s, errors } = await client.models.Shipment.create({
    id, agreementId: c.agreement.id, sellerId: c.agreement.recipientId, buyerId: c.agreement.senderId, method, status: 'CREATED',
    ...(extra.externalTracking ? {} : { handoverCodeExpiresAt: handoverExpiry() }),
    participants: c.agreement.participants, createdAt: new Date().toISOString(), ...extra,
  });
  if (errors?.length || !s) {
    // Never leave activeShipmentId pointing at a shipment that doesn't exist: every later action would fail BOOKING_PENDING.
    if (c.reservedShipmentId) await bookingReview(client, c.agreement, id); // a provider booking already exists
    else await updateAgreementIf(client, { id: c.agreement.id, activeShipmentId: c.agreement.activeShipmentId ?? null, deliveryBookingState: null, lastUpdatedBy: c.sub }, { activeShipmentId: { eq: id } });
    fail('CREATE_FAILED', errors?.[0]?.message);
  }
  if (!extra.externalTracking) await setHandoverCode(client, s!.id, code, env.HANDOVER_CODE_KEY, s!.handoverCodeExpiresAt ?? handoverExpiry());
  if (!(await moveAgreement(client, c.agreement, 'IN_PROGRESS', { deliveryMethod: method, activeShipmentId: s.id, deliveryBookingState: 'COMPLETE' }, c.sub))) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
  // Buyer gets the handover code by push + SMS. The seller never sees it in the app.
  if (extra.externalTracking) return { s, code };
  const { data: b } = await client.models.User.get({ id: c.agreement.senderId });
  if (b?.isPhoneVerified) await bestEffortSms(b.phoneNumber, `Cleer: your handover code for "${c.agreement.description}" is ${code}. Only give it to the rider/seller AFTER you have checked the item.`);
  return { s, code };
}

/** Seller's sealed-parcel photos, recorded once at the start of any delivery method. */
async function recordPacking(c: Ctx, s: any) {
  const keys: string[] = Array.isArray(c.p.packingPhotoKeys) ? c.p.packingPhotoKeys : [];
  if (!keys.length) return;
  assertMedia(keys);
  await appendDeliveryEvent(client, s, { type: 'PACKING_PHOTO', source: 'SELLER_APP', actorId: c.sub, mediaKeys: keys, lat: c.p.lat, lng: c.p.lng });
}
const PHONE_TYPES = new Set(['SMART', 'BASIC', 'VOICE']);
const phoneTypeOf = (v: unknown) => PHONE_TYPES.has(String(v)) ? String(v) : 'SMART';
const optionalPhone = (v: unknown) => {
  const raw = String(v ?? '').replace(/[\s()-]/g, '');
  if (!raw) return undefined;
  const e164 = raw.startsWith('+') ? raw : `+234${raw.replace(/^0/, '')}`;
  if (!/^\+[1-9]\d{9,14}$/.test(e164)) fail('INVALID_PHONE', 'Check the phone number and try again.');
  return e164;
};
const shortText = (v: unknown, max: number) => { const t = String(v ?? '').trim(); return t ? t.slice(0, max) : undefined; };

const ACTIONS: Record<string, (c: Ctx) => Promise<any>> = {
  async get(c) {
    if (!c.shipment) return { shipment: null, events: [], bookingPending: !!c.agreement.activeShipmentId };
    const events = await listAll<any>(nextToken => client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: c.shipment.id }, { sortDirection: 'ASC', nextToken }));
    const fee = c.shipment.riderFeeAgreementId && c.shipment.orderedById === c.sub ? (await client.models.Agreement.get({id:c.shipment.riderFeeAgreementId})).data : null;
    return { shipment: c.shipment, events, canExtendInspection: canExtendInspection(c, events),
      riderPayment: fee ? {id:fee.id,amount:fee.amount,status:fee.status,payerId:fee.senderId} : null };
  },
  async extendInspection(c) {
    buyer(c);
    const s = needShipment(c);
    const events = await listAll<any>(nextToken => client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: s.id }, { nextToken }));
    if (!canExtendInspection(c, events)) fail('INSPECTION_EXTENSION_UNAVAILABLE', 'This inspection deadline cannot be extended.');
    const now = new Date().toISOString();
    const releaseEligibleAt = new Date(Date.parse(c.agreement.releaseEligibleAt) + 86_400_000).toISOString();
    const updated = await updateAgreementIf(client, {
      id: c.agreement.id, releaseEligibleAt, inspectionExtendedAt: now, lastUpdatedBy: c.sub,
    }, { and: [
      { status: { eq: 'READY_FOR_RELEASE' } },
      { releaseEligibleAt: { eq: c.agreement.releaseEligibleAt } },
      { releaseEligibleAt: { gt: now } },
      { or: [{ inspectionExtendedAt: { attributeExists: false } }, { inspectionExtendedAt: { eq: null } }] },
      { or: [{ autoReleaseBlocked: { attributeExists: false } }, { autoReleaseBlocked: { ne: true } }] },
      { or: [{ payoutHold: { attributeExists: false } }, { payoutHold: { ne: true } }] },
    ] });
    if (!updated) fail('CHANGED', 'The agreement changed. Refresh to check the current deadline.');
    if (c.agreement.recipientId) {
      await createActivityRecord(client, c.agreement.recipientId, 'DELIVERY', 'Inspection deadline updated',
        'The buyer added 24 hours to check the item. Open the agreement to see the new deadline.', c.agreement.id)
        .catch(() => logger.warn('Could not notify seller about inspection extension', { agreementId: c.agreement.id }));
    }
    return { releaseEligibleAt };
  },

  // ---------- COURIER ----------
  async quotes(c) {
    seller(c);
    const pickup = cleanPlace(c.p.pickup), dropoff = cleanPlace(c.p.dropoff);
    const weightKg = Math.min(50, Math.max(0.1, Number(c.p.weightKg) || 1));
    const dimensions = c.p.dimensions;
    if (dimensions != null &&
        [dimensions.length, dimensions.width, dimensions.height].some(value =>
          typeof value !== 'number' || !Number.isFinite(value) || value < 1 || value > 200)) {
      fail('INVALID_DIMENSIONS', 'Enter the parcel length, width and height in centimetres, between 1 and 200.');
    }
    const parcel = dimensions && { length: dimensions.length, width: dimensions.width, height: dimensions.height };
    const couriers = enabledCouriers();
    const results = await Promise.allSettled(couriers.map(cp => cp.quote(pickup, dropoff, weightKg, c.agreement.amount, parcel)));
    const routed = routeQuotes({
      quotes: results.flatMap(r => r.status === 'fulfilled' ? r.value : []).filter(q => Number.isFinite(q.price) && q.price > 0),
      capabilities: name => couriers.find(cp => cp.name === name)?.capabilities,
      valueNgn: c.agreement.amount, deliveryClass: deliveryClassOf(c.agreement), sort: parseSort(c.p.sort), unknownCapNgn: unknownCapFrom(),
      optionalCover: c.p.withCover === true, markupNgn: deliveryMarkupFrom(),
    });
    // Each quote is bound to this agreement, seller, price and these addresses; booking uses only the signed values.
    const quotes = routed.quotes.map(q => ({ ...q, quoteToken: signQuote(env.HANDOVER_CODE_KEY, { a: c.agreement.id, s: c.sub, provider: q.provider, quoteId: q.quoteId, price: q.price, cover: q.coverNgn, markup: q.markupNgn, pickup, dropoff }, q.expiresAt) }));
    return { quotes, hidden: routed.hidden, deliveryClass: deliveryClassOf(c.agreement), unavailable: results.filter(r => r.status === 'rejected').length };
  },
  async attachInternationalTracking(c) {
    return addSellerTracking(c, false);
  },
  async attachDomesticTracking(c) {
    return addSellerTracking(c, true);
  },
  async bookCourier(c) {
    seller(c);
    // Reject an existing delivery before making a chargeable provider call.
    // Same rule as createShipment: a CREATED shipment (e.g. a rider awaiting their fee) must be cancelled first.
    if (c.shipment && ACTIVE.has(c.shipment.status)) fail('SHIPMENT_EXISTS', 'Cancel the current delivery first.');
    const { provider, quoteId, pickup, dropoff, price, cover = 0, markup = 0 } = verifyQuote(env.HANDOVER_CODE_KEY, c.p.quoteToken, c.agreement.id, c.sub);
    const cp = courierByName(provider);
    // Cover is only ever priced for couriers whose adapter buys it (coverOptions); never book without it once charged.
    if (cover > 0 && !cp.capabilities?.coverOptions?.length) fail('QUOTE_INVALID', 'Get prices again before booking.');
    c.reservedShipmentId = await reserveDeliverySlot(client, c.agreement, c.sub);
    let bk;
    try { bk = await cp.book(quoteId, pickup, dropoff, { agreementId: c.agreement.id, description: c.agreement.description, ...(cover > 0 ? { coverNgn: cover } : {}) }); }
    catch { await bookingReview(client, c.agreement, c.reservedShipmentId); fail('BOOKING_PENDING', 'Booking confirmation is pending review. Do not book again.'); }
    const { s } = await createShipment(c, 'COURIER', { provider, providerRef: bk.providerRef, trackingUrl: bk.trackingUrl, eta: bk.eta, quotedPrice: fromKobo(toKobo(price) + toKobo(cover) + toKobo(markup)), pickup, dropoff, status: 'BOOKED' });
    await appendDeliveryEvent(client, s, { type: 'BOOKED', source: 'COURIER_API', actorId: c.sub, note: `${provider} · ${bk.providerRef}` });
    await recordPacking(c, s);
    await notifyBuyer(c, 'Courier booked', `${provider} will pick up your item. Track it live in the app.`);
    return { shipment: s };
  },

  // ---------- RIDER (basic phone, USSD/SMS/voice) ----------
  async assignRider(c) {
    const phone = String(c.p.phone ?? '').replace(/[\s()-]/g, '');
    const riderPhone = phone.startsWith('+') ? phone : `+234${phone.replace(/^0/, '')}`;
    if (!/^\+[1-9]\d{9,14}$/.test(riderPhone)) fail('INVALID_PHONE');
    // Fee through Cleer is optional: a rider on a basic phone can't accept it online, so the requester may pay them directly.
    const payThroughCleer = c.p.feeAmount != null && c.p.feeAmount !== '' && Number(c.p.feeAmount) !== 0;
    if (!payThroughCleer) {
      if (!isSeller(c.agreement, c.sub)) fail('FORBIDDEN', 'Only the seller can assign a rider without a Cleer fee.');
      const riderPhoneType = phoneTypeOf(c.p.phoneType);
      const { s } = await createShipment(c, 'RIDER', { riderName: c.p.name, riderPhone, riderRef: riderRef(), riderPhoneType, dropoff: c.p.dropoff, status: 'BOOKED', orderedById: c.sub });
      await appendDeliveryEvent(client, s, { type: 'RIDER_ASSIGNED', source: 'SELLER_APP', actorId: c.sub, note: `${c.p.name ?? ''} ${riderPhone.slice(0, 7)}***`.trim() });
      await recordPacking(c, s);
      if (c.p.riderPhotoKey) { assertMedia([c.p.riderPhotoKey]); await appendDeliveryEvent(client, s, { type: 'RIDER_PHOTO', source: 'SELLER_APP', actorId: c.sub, mediaKeys: [c.p.riderPhotoKey], lat: c.p.lat, lng: c.p.lng }); }
      const link = await issueRiderLink(s);
      // A smartphone gets the link first; a basic phone gets the USSD and SMS replies first; a rider who can't read gets a call.
      const text = riderPhoneType === 'SMART'
        ? `Cleer delivery ${s.riderRef}. Open ${link} to update delivery and share location, ${riderReplyHelp(s.riderRef ?? "")}`
        : `Cleer delivery ${s.riderRef}. Dial ${process.env.USSD_CODE ?? '*347*123#'} ${riderReplyHelp(s.riderRef ?? "")}`;
      const notificationSent = await bestEffortSms(riderPhone, text);
      if (riderPhoneType === 'VOICE') {
        await getMessaging().callWithMessage(riderPhone, `This is Cleer. For delivery ${String(s.riderRef).split('').join(' ')}, press 1 when picked up, 2 when on the way, or 3 when delivered.`)
          .catch(() => logger.warn('Rider voice call unavailable'));
      }
      await notifyBuyer(c, 'Rider assigned', `${c.p.name ?? 'A rider'} is bringing your item. Check it before you share your handover code.`);
      return { shipment: s, riderLink: link, notificationSent, riderPayment: null };
    }
    const feeAmount = Number(c.p.feeAmount);
    if (!Number.isFinite(feeAmount) || feeAmount < 100 || c.p.acceptFee !== true) fail('FEE_ACCEPTANCE_REQUIRED', 'Accept the delivery fee (minimum ₦100).');
    if (c.agreement.currency !== 'NGN') fail('UNSUPPORTED_CURRENCY');
    const payeeId = await riderPayee(client, riderPhone, c.p.riderUserId);
    if (payeeId === c.sub) fail('SELF_PAYMENT');
    let s = c.shipment;
    if (s && ACTIVE.has(s.status)) {
      // Retrying the same assignment (for example after a timeout) completes it; anything else is a second delivery.
      if (s.status !== 'CREATED' || s.method !== 'RIDER' || s.orderedById !== c.sub || s.riderPhone !== riderPhone || s.riderFeeAmount !== feeAmount) fail('SHIPMENT_EXISTS');
    } else {
      const ref = riderRef();
      const created = await createShipment(c, 'RIDER', { riderName: c.p.name, riderPhone, riderRef: ref, riderPhoneType: phoneTypeOf(c.p.phoneType), dropoff: c.p.dropoff,
        status: 'CREATED', orderedById: c.sub, riderUserId: payeeId, riderFeeAmount: feeAmount });
      s = created.s;
      await appendDeliveryEvent(client, s, { type: 'RIDER_ASSIGNED', source: isSeller(c.agreement, c.sub) ? 'SELLER_APP' : 'BUYER_APP', actorId: c.sub, note: `${c.p.name ?? ''} ${riderPhone.slice(0, 7)}***`.trim() });
      if (isSeller(c.agreement, c.sub)) await recordPacking(c, s);
    }
    const fee = await createRiderFee(client, c.agreement, s, c.sub, feeAmount, true, payeeId);
    const saved = await client.models.Shipment.update({ id:s.id, riderFeeAgreementId:fee.id });
    if (saved.errors?.length || !saved.data) fail('FEE_CREATE_FAILED');
    s = saved.data;
    const link = await issueRiderLink(s);
    const notificationSent = await bestEffortSms(riderPhone, `Cleer delivery ${s.riderRef}. Review and accept your ₦${feeAmount} fee, verify your payout details and update this delivery: ${link}`);
    return { shipment:s, riderLink:link, notificationSent, // The fee is always created with the requester as payer (createRiderFee refuses anything else), so say so directly:
      // the stored record's sender did not always come back in this reply.
      riderPayment:{id:fee.id,amount:fee.amount ?? feeAmount,status:fee.status,payerId:c.sub} };
  },
  async shareRiderLink(c) {
    const s = needShipment(c);
    if (s.method !== 'RIDER' || (s.orderedById ?? c.agreement.recipientId) !== c.sub) fail('FORBIDDEN');
    return {riderLink:await issueRiderLink(s),notificationSent:false};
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
    const busDriverPhone = optionalPhone(c.p.driverPhone), busAgentPhone = optionalPhone(c.p.agentPhone);
    const busPlate = shortText(c.p.busPlate, 16)?.toUpperCase();
    const { s } = await createShipment(c, 'BUS', { busCompany, originPark, destinationPark, waybillNumber, packingVideoKey, busPlate, busDriverPhone, busAgentPhone, status: 'IN_TRANSIT' });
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
    if (!Number.isFinite(Date.parse(at)) || Date.parse(at) < Date.now()) fail('MEETUP_TIME_PAST', 'Choose a meeting time in the future.');
    const wait = [15, 30, 60].includes(Number(c.p.waitMinutes)) ? Number(c.p.waitMinutes) : 30;
    const extra = { meetupPlace: place, meetupAt: at, meetupWaitMinutes: wait, meetupFlexible: c.p.flexible !== false };
    if (s && ACTIVE.has(s.status) && s.method !== 'MEETUP') fail('SHIPMENT_EXISTS', 'Cancel the current delivery first.');
    if (!s || !ACTIVE.has(s.status)) s = (await createShipment(c, 'MEETUP', { ...extra, status: 'BOOKED' })).s;
    else {
      if (['DELIVERED', 'ISSUE'].includes(s.status)) fail('TOO_LATE', 'This handover has already been recorded.');
      await client.models.Shipment.update({ id: s.id, ...extra });
    }
    if (c.agreement.recipientId) {
      await createActivityRecord(client, c.agreement.recipientId, 'DELIVERY', 'Meetup details', `The buyer set the meetup: ${place.name}. Open the delivery screen for the time.`, c.agreement.id)
        .catch(() => logger.warn('Could not notify seller about meetup'));
    }
    await appendDeliveryEvent(client, s, { type: 'MEETUP_SET', source: isSeller(c.agreement, c.sub) ? 'SELLER_APP' : 'BUYER_APP', actorId: c.sub, note: `${place.name} · ${at}`, lat: place.lat, lng: place.lng });
    return { shipment: s };
  },
  async meetupCheckin(c) {
    const s = needShipment(c);
    // A fresh, accurate fix clearly away from the agreed place is refused. No location (web without GPS, permission
    // denied) still checks in, and the event records that no location was given.
    if (checkAtDoor(s.meetupPlace as any, { lat: c.p.lat, lng: c.p.lng, accuracyM: c.p.accuracyM, at: new Date().toISOString() }, Date.now(), MEETUP_RADIUS_M) === 'TOO_FAR') {
      fail('TOO_FAR', 'You’re not at the meetup point yet. Check in when you’re within 50 m of it.');
    }
    await appendDeliveryEvent(client, s, { type: 'MEETUP_CHECKIN', source: isSeller(c.agreement, c.sub) ? 'SELLER_APP' : 'BUYER_APP', actorId: c.sub, lat: c.p.lat, lng: c.p.lng, accuracyM: c.p.accuracyM });
    return { ok: true };
  },
  /** Either side says they are running late; the other side is told. */
  async meetupLate(c) {
    const s = needShipment(c);
    if (s.method !== 'MEETUP') fail('NOT_MEETUP');
    const minutes = [10, 20, 30].includes(Number(c.p.minutes)) ? Number(c.p.minutes) : 10;
    const fromSeller = isSeller(c.agreement, c.sub);
    await appendDeliveryEvent(client, s, { type: 'MEETUP_LATE', source: fromSeller ? 'SELLER_APP' : 'BUYER_APP', actorId: c.sub, note: `Running ${minutes} min late` });
    const other = fromSeller ? c.agreement.senderId : c.agreement.recipientId;
    if (other) await createActivityRecord(client, other, 'DELIVERY', 'Running late', `The ${fromSeller ? 'seller' : 'buyer'} is running about ${minutes} minutes late for your meetup.`, c.agreement.id).catch(() => undefined);
    return { ok: true };
  },
  /** Buyer says the parcel is not at the park or door yet. Recorded as proof and the seller is told; nothing is released by this. */
  async notArrived(c) {
    buyer(c); const s = needShipment(c);
    if (['DELIVERED', 'CONFIRMED'].includes(s.status)) fail('ALREADY_DELIVERED', 'This delivery has already been recorded.');
    await appendDeliveryEvent(client, s, { type: 'NOT_ARRIVED', source: 'BUYER_APP', actorId: c.sub, lat: c.p.lat, lng: c.p.lng });
    if (c.agreement.recipientId) await createActivityRecord(client, c.agreement.recipientId, 'DELIVERY', 'Buyer says it has not arrived', 'The buyer checked and the parcel is not there yet. Follow up with your courier, rider or park.', c.agreement.id).catch(() => undefined);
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
    if (s.status === 'DELIVERED') fail('ALREADY_DELIVERED', 'This delivery has already been recorded.');
    const result = await checkHandoverCode(client, s, String(c.p.code ?? ''), env.HANDOVER_CODE_KEY);
    if (result === 'EXPIRED') fail('CODE_EXPIRED', 'The code expired. Ask the buyer to get a new code in Cleer.');
    if (result === 'LOCKED') fail('CODE_LOCKED', 'Too many wrong codes. Try again in 30 minutes.');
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
    // Where the buyer was when they confirmed (for bus parcels, proof they were at the park). Optional: web may have none.
    const at = typeof c.p.lat === 'number' && typeof c.p.lng === 'number' ? { lat: c.p.lat, lng: c.p.lng, accuracyM: c.p.accuracyM } : {};
    await appendDeliveryEvent(client, s, { type: 'BUYER_CONFIRMED', source: 'BUYER_APP', actorId: c.sub, mediaKeys: c.p.photoKeys, ...at });
    if (!(await moveAgreement(client, c.agreement, 'READY_FOR_RELEASE', { releaseEligibleAt: now }, c.sub))) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
    return { ok: true };
  },
  /** Either side. Blocks auto-release until an admin reviews the proof. */
  async reportIssue(c) {
    const s = needShipment(c);
    assertMedia(c.p.photoKeys);
    await client.models.Shipment.update({ id: s.id, status: 'ISSUE' });
    await appendDeliveryEvent(client, s, { type: 'ISSUE', source: isSeller(c.agreement, c.sub) ? 'SELLER_APP' : 'BUYER_APP', actorId: c.sub, note: c.p.note, mediaKeys: c.p.photoKeys });
    await holdRelease(client, c.agreement, 'DELIVERY_ISSUE', c.sub);
    return { ok: true };
  },
  async cancel(c) {
    const s = needShipment(c);
    if (s.riderFeeAgreementId) {
      if (s.orderedById !== c.sub) fail('FORBIDDEN');
      if (!['CREATED','BOOKED'].includes(s.status)) fail('MUST_DISPUTE');
      // Works whether the fee is unpaid, already expired, or paid (refunded to the payer).
      await endRiderFee(client, s, c.sub);
    } else seller(c);
    if (['DELIVERED', 'CONFIRMED'].includes(s.status)) fail('TOO_LATE');
    if (s.method === 'COURIER' && s.providerRef) await courierByName(s.provider).cancel(s.providerRef).catch(e => logger.warn('courier cancel failed', { e }));
    await client.models.Shipment.update({ id: s.id, status: 'CANCELLED' });
    await appendDeliveryEvent(client, s, { type: 'CANCELLED', source: 'SELLER_APP', actorId: c.sub, note: c.p.reason });
    await client.models.Agreement.update({ id: c.agreement.id, activeShipmentId: null, lastUpdatedBy: c.sub });
    return { ok: true };
  },
  async resendCode(c) {
    buyer(c); const s = needShipment(c);
    if (s.status === 'DELIVERED') fail('ALREADY_DELIVERED', 'This delivery has already been recorded.');
    const code = sixDigitCode();
    const expiresAt = handoverExpiry();
    await setHandoverCode(client, s.id, code, env.HANDOVER_CODE_KEY, expiresAt);
    await client.models.Shipment.update({ id: s.id, handoverCodeHash: null, handoverCodeExpiresAt: expiresAt });
    return { handoverCode: code }; // shown only to the buyer
  },
};

export async function markDelivered(c: { sub: string; agreement: any }, s: any, source: string, p: any = {}) {
  const now = new Date().toISOString();
  const result: any = await client.graphql({
    query: 'mutation RecordHandover($input: UpdateShipmentInput!, $condition: ModelShipmentConditionInput) { updateShipment(input: $input, condition: $condition) { id } }',
    variables: { input: { id: s.id, status: 'DELIVERED', deliveredAt: now }, condition: { status: { eq: s.status } } },
  });
  if (result.errors?.length || !result.data?.updateShipment) fail('CHANGED', 'This delivery changed. Refresh to see its current status.');
  await appendDeliveryEvent(client, s, { type: 'CODE_CONFIRMED', source, actorId: c.sub, lat: p.lat, lng: p.lng, mediaKeys: p.photoKeys });
  // v6: window comes from shared rules (meetup = instant release, perishable 2h, Gold 12h, else 24h).
  await startInspection(client, c.agreement, c.sub, { deliveryMethod: s.method });
  return { ok: true };
}

function canExtendInspection(c: Ctx, events: any[]) {
  const a = c.agreement;
  return isBuyer(a, c.sub) && a.category === 'physical_goods' && a.disbursementType === 'ONE_TIME' &&
    a.status === 'READY_FOR_RELEASE' && !a.isPerishable && !a.inspectionExtendedAt &&
    !a.autoReleaseBlocked && !a.payoutHold && Date.parse(a.releaseEligibleAt) > Date.now() &&
    c.shipment?.status === 'DELIVERED' && events.some(e => e.type === 'CODE_CONFIRMED');
}

async function addSellerTracking(c: Ctx, domestic: boolean) {
  seller(c);
  if (c.agreement.category !== 'physical_goods' || c.agreement.disbursementType !== 'ONE_TIME' ||
      !['FUNDED', 'IN_PROGRESS'].includes(c.agreement.status) || c.agreement.payoutHold || c.agreement.autoReleaseBlocked) {
    fail('TRACKING_UNAVAILABLE', 'Add tracking to a paid product order before it is marked delivered.');
  }
  if (c.shipment?.status === 'CONFIRMED') fail('TRACKING_UNAVAILABLE', 'The buyer already confirmed this delivery.');
  const tracking = domestic ? domesticTracking(c.p) : internationalTracking(c.p);
  const { s } = await createShipment(c, 'COURIER', { ...tracking, status: 'IN_TRANSIT' });
  await appendDeliveryEvent(client, s, {
    type: 'BOOKED', source: 'SELLER_APP', actorId: c.sub,
    note: `Seller added ${tracking.provider} tracking ${tracking.waybillNumber} · ${tracking.destinationCountry}`,
    mediaKeys: c.p.waybillPhotoKey ? [c.p.waybillPhotoKey] : [],
  });
  await recordPacking(c, s);
  await notifyBuyer(c, domestic ? 'Courier waybill added' : 'Overseas tracking added',
    'The seller added a courier tracking number. Open the delivery screen for details. Confirm only after you receive and check your parcel.');
  return { shipment: s };
}

async function notifyBuyer(c: Ctx, heading: string, text: string) {
  if (c.agreement.senderId) await createActivityRecord(client, c.agreement.senderId, 'DELIVERY', heading, text, c.agreement.id, undefined, c.agreement.description);
}

const riderReplyHelp = (ref: string) => `or dial ${process.env.USSD_CODE ?? '*347*123#'} or reply by SMS:\nPICKUP ${ref}\nDELIVERED ${ref} <buyer code>\nPROBLEM ${ref} <note>`;

async function bestEffortSms(phone: string, message: string) {
  try { await getMessaging().sendSms(phone,message); return true; }
  catch { logger.warn('Delivery SMS unavailable; in-app code/manual rider link retained'); return false; }
}
async function issueRiderLink(s: any) {
  const base = process.env.RIDER_GATEWAY_URL;
  if (!base || !base.startsWith('https://')) fail('RIDER_LINK_UNAVAILABLE');
  const token = randomBytes(32).toString('base64url');
  const r = await client.models.RiderAccess.create({id:sha256(token),shipmentId:s.id,phone:s.riderPhone,expiresAt:new Date(Date.now()+48*3600000).toISOString()});
  if (r.errors?.length || !r.data) fail('LINK_FAILED');
  return `${base}#${token}`;
}
