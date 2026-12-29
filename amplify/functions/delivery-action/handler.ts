import { moneyUpdate } from '../shared/payment-settlement';
import { parcelBack } from '../shared/rider-return';
import { giveNewAddress } from '../shared/rider-new-address';
import { changeBeforeBooking, paidAddressChanged } from '../shared/paid-address-change';
import { EXPIRED_CHECKOUT_ACTOR, CHECKOUT_EDIT_LOCK_MS } from '../shared/checkout-attempt-policy';
import { courierQuietSince } from '../shared/delivery-watch';
import { stopPickup } from '../shared/wrong-rider';
import { sendTermiiWhatsAppTemplate } from '../shared/termii-whatsapp';
import { domesticTracking, internationalTracking } from '../shared/international-tracking';
import { abroadShippedAlert } from '../shared/abroad-alerts';
import { reserveDeliverySlot, bookingReview, releaseDeliverySlot, courierWalletLow, walletLowToday } from '../shared/delivery-booking';
import { cleanPlace, courierPlace, dropoffPlace, nigerianPhone, cleanPickup, cleanParcel, signQuote, verifyQuote, signPrequote, verifyPrequote, pickupHash, dropoffHash, dropoffArea, sealDropoff, sealAddress, openAddress, type PreQuote, type BoundQuote } from '../shared/courier-quote';
import { itemAmountOf, deliveryFeeOf } from '../shared/rules';
import { withinRateLimit } from '../shared/rate-limit';
import { quoteCommitFields, storedPlace, buyerMayDeclineDelivery, deliveryWhenOf, type QuoteContext as CommitContext } from '../shared/delivery-commit';
import { fundedTopUp, useTopUp, currentTopUp, releaseTopUp, declineTopUp as declineTopUpRequest } from '../shared/delivery-topup';
import { requestSellerPayment, fundedSellerPayment, spendSellerPayment, unspendSellerPayment, currentSellerPayment } from '../shared/delivery-seller-payment';
import { holdRelease } from '../shared/dispute-holds';
import { finishAcceptanceAfterDeliveryChoice, finalizeCancel } from '../shared/cancel';
import { isSellerFault, isBuyerChoice, lateEnough, refusedStatusReason, doorView, REFUSAL_LABELS, type RefusalReason } from '../shared/door-outcome';
import { RULES } from '../shared/rules';
import { chooseDoorPay, doorPayStatus, issueDoorRiderLink } from '../shared/door-pay';
import { issueRiderLink as issueSharedRiderLink } from '../shared/rider-link';
import { heldForRider, paidFromHeld } from '../shared/held-rider-fee';
import { needsRiderBank, BANK_OPEN, createRiderFee, riderPayee, riderFeeFunded, bookFundedRiderShipment, endRiderFee } from '../shared/rider-payments';
import { assertOwnUploads } from '../shared/upload-ownership';
import { checkAtDoor, MEETUP_RADIUS_M } from '../shared/door-check';
import { activeStaff, formerStaff, STAFF_DELIVERY_ACTIONS, STAFF_ROLE_REFUSAL } from '../shared/store-staff';
import { bookReturn } from '../shared/return-shipping';
import { kindOf, proofOf, usesHandoverCode, refusalFor, allowedActions, courierName, moveShipment, isActive, type Role, type Kind , courierOfferRefusal } from '../shared/delivery-rules';
import { listAll } from '../shared/list-all';
import { recordDeliveryPrice, deliveryEstimate } from '../shared/delivery-estimate';
import { cleanQuery, configuredPlaceSearch, venuePoint } from '../shared/place-search';
import { riderText, riderLang, ussdCode } from '../shared/rider-texts';
import { ensurePickupCode, pickupCodeFor } from '../shared/rider-web';
import { buyerPhoneChecked } from '../shared/paid-locked';
import { refuseWhileLocked } from '../shared/takeover-lock';
import { requireReleaseApproval, pinPepper, pinEnforced } from '../shared/pin';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { Logger } from '@aws-lambda-powertools/logger';
import { env } from '$amplify/env/delivery-action';
import type { Schema } from '../../data/resource';
import { caller, fail, isBuyer, isSeller, isParticipant } from '../shared/auth.utils';
import { appendDeliveryEvent, sixDigitCode, riderRef } from '../shared/proof-chain';
import { checkHandoverCode, currentHandoverCode, handoverExpiry, setHandoverCode } from '../shared/handover-code';
import { moveAgreement } from '../shared/agreement-state';
import { updateAgreementIf } from '../shared/conditional-update';
import { startInspection } from '../shared/inspection';
import { enabledCouriers, courierByName, nextPracticeStep, quoteLabel } from '../shared/providers/courier-provider';
import { applyCourierStatus } from '../shared/courier-status';
import { routeQuotes, deliveryClassOf, parseSort, unknownCapFrom, deliveryMarkupFrom } from '../shared/courier-router';
import { toKobo, fromKobo } from '../shared/money';
import { getMessaging } from '../shared/providers/messaging-provider';
import { dealCallCheck, startDealCall } from '../shared/deal-call';
import { createActivityRecord } from '../shared/activity.utils';
import { randomBytes, createHmac, timingSafeEqual } from 'node:crypto';
import { sha256 } from '../shared/proof-chain';

const logger = new Logger({ serviceName: 'delivery-action' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

type Ctx = { sub: string; role: Role; agreement: any; shipment: any | null; p: any; reservedShipmentId?: string };

/**
 * deliveryAction(agreementId, action, payload) — the only write path for Shipment/DeliveryEvent from the app.
 * Returns { shipment, events?, quotes?, handoverCode? } as JSON.
 */
export const handler: Schema['deliveryAction']['functionHandler'] = async (event) => {
  // The schedule (EventBridge), never a customer: an app call always carries the caller and its arguments.
  if ((event as any)?.mode === 'autoBookPaid' && !(event as any).identity && !(event as any).arguments) return JSON.stringify(await autoBookPaid()) as any;
  const { sub } = caller(event);
  const { agreementId, action } = event.arguments;
  const p = typeof event.arguments.payload === 'string' ? JSON.parse(event.arguments.payload) : (event.arguments.payload ?? {});
  // Before payment: the buyer is shown courier prices and commits one to the deal. No shipment exists yet.
  if (action === 'prequote') return JSON.stringify(await prequote(sub, agreementId, p));
  if (action === 'priceCheck') return JSON.stringify(await priceCheck(sub, p));
  if (action === 'selectQuote') return JSON.stringify(await selectQuote(sub, agreementId, p));
  if (action === 'setPickup') return JSON.stringify(await setPickup(sub, agreementId, p));
  if (action === 'myPickup') return JSON.stringify(await myPickup(sub, p));
  // The caller's own last delivery address, to prefill the next deal. Never anyone else's.
  if (action === 'myDropoff') {
    const raw = ((await client.models.User.get({ id: sub })).data as any)?.savedDropoff;
    const d = raw ? openAddress(env.HANDOVER_CODE_KEY, raw) : null;
    return JSON.stringify({ dropoff: d ? { name: d.name ?? null, address: d.address ?? null, state: d.state ?? null, phone: d.phone ?? null, altPhone: d.altPhone ?? null } : null });
  }
  // The riders this seller used before, newest first: only ever shown to the seller.
  if (action === 'myRiders') {
    const raw = ((await client.models.User.get({ id: sub })).data as any)?.savedRiders;
    let riders: any[] = [];
    try { riders = Array.isArray(raw) ? raw : JSON.parse(raw ?? '[]'); } catch { riders = []; }
    return JSON.stringify({ riders: riders.filter(r => r && typeof r.phone === 'string').slice(0, 5) });
  }
  if (action === 'confirmParcel') return JSON.stringify(await confirmParcel(sub, agreementId, p));
  // A deal the buyer made with their address on it: the seller prices it and picks, the buyer reviews and pays.
  if (action === 'sellerQuotes') return JSON.stringify(await sellerQuotes(sub, agreementId, p));
  if (action === 'sellerChooseDelivery') return JSON.stringify(await sellerChooseDelivery(sub, agreementId, p));
  if (action === 'setDropoff') return JSON.stringify(await setDropoff(sub, agreementId, p));
  // Meetup venue search (Stadia Maps, server side so the key never reaches a browser). Nigeria only.
  if (action === 'searchPlaces') {
    const q = cleanQuery(p.q);
    if (!q) return JSON.stringify({ status: 'ready', places: [] });
    if (!await withinRateLimit('place-search', sub, 120, 3600)) fail('RATE_LIMITED', 'Too many searches. Try again in a little while.');
    return JSON.stringify(await configuredPlaceSearch(q, venuePoint(p.near?.lat, p.near?.lng)));
  }
  // While the buyer types their address, before any deal: what delivery usually costs on that route.
  if (action === 'deliveryEstimate') {
    if (!await withinRateLimit('delivery-estimate', sub, 60, 3600)) fail('RATE_LIMITED', 'Too many price checks. Try again in a little while.');
    return JSON.stringify({ estimate: await deliveryEstimate({ fromState: p.fromState, toState: p.toState, itemNgn: Number(p.itemNgn) || 0 }) });
  }
  const { data: agreement } = await client.models.Agreement.get({ id: agreementId });
  if (!agreement) fail('NOT_FOUND');
  // Shop staff (Managers and Packers) act as the seller on the shop's orders, for delivery steps only.
  let actor = sub;
  if (!isParticipant(agreement, sub)) {
    // Anyone else is told nothing about the order. Someone on (or once on) the shop's team is told plainly why not.
    const { staff, store } = agreement!.storefrontListingId || agreement!.paymentLinkId ? await shippingStaffFor(sub, agreement!) : { staff: null, store: null };
    if (!staff) {
      if (!store || !await formerStaff(client, sub, store)) fail('NOT_FOUND');
      const { data: me } = await client.models.User.get({ id: sub });
      if (['FROZEN', 'CLOSED'].includes((me as any)?.accountStatus ?? '')) fail('ACCOUNT_RESTRICTED', 'Your Cleer account is restricted, so you can’t act for a shop right now.');
      const rows = (await client.models.StoreStaff.staffByUser({ staffUserId: sub })).data ?? [];
      const row = rows.find((r: any) => r.storefrontId === store && r.status === 'ACTIVE');
      fail('FORBIDDEN', row ? STAFF_ROLE_REFUSAL : 'You’re no longer on this shop’s team.');
    }
    actor = agreement!.recipientId!;
    logger.info('staff delivery action', { staffUserId: sub, ownerId: actor, action, agreementId });
  }
  const role: Role = actor !== sub ? 'STAFF' : isSeller(agreement, sub) ? 'SELLER' : 'BUYER';
  // Deal chat's call button: the buyer and seller only, never shop staff (shared/deal-call.ts).
  if (action === 'callCheck') return JSON.stringify(role === 'STAFF' ? { available: false } : dealCallCheck(agreement, sub));
  // Pay on delivery by QR (shared/door-pay.ts): the buyer and the seller only. Before payment, so no shipment is needed.
  if (action === 'doorPayStatus' || action === 'doorPayChoose' || action === 'doorPayRiderLink') {
    if (role === 'STAFF') fail('FORBIDDEN', 'Only the buyer and the seller can do this.');
    if (action === 'doorPayStatus') return JSON.stringify(await doorPayStatus(client, agreement, sub));
    if (action === 'doorPayChoose') {
      const out = await chooseDoorPay(client, agreement, sub, p.on !== false, (userId, heading, text) => tell(userId, heading, text, agreement));
      logger.info('door pay choice', { agreementId, on: out.chosen });
      return JSON.stringify(out);
    }
    const link = await issueDoorRiderLink(client, agreement, sub);
    logger.info('door pay rider link made', { agreementId });
    return JSON.stringify(link);
  }
  if (action === 'callOther') {
    if (role === 'STAFF') fail('FORBIDDEN', 'Only the buyer and the seller can call on this deal.');
    return JSON.stringify(await startDealCall(client, agreement, sub, env.HANDOVER_CODE_KEY));
  }
  const fn = ACTIONS[action];
  if (!fn) fail('UNKNOWN_ACTION');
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
  const ctx: Ctx = { sub: actor, role, agreement, shipment, p };
  // The rider can't start until their fee is secured. The buyer's own confirmation never depends on the seller's fee.
  if (shipment?.riderFeeAgreementId && ['markPickedUp','confirmCode'].includes(action) && !await riderFeeFunded(client,shipment)) fail('RIDER_FEE_UNPAID');
  // One gate for every action: who may do what, for this kind of delivery, at this stage (shared/delivery-rules.ts).
  // The app draws its buttons from the same rules (`actions` in get), so it never offers a step that is refused here.
  const refused = refusalFor({ action, role, actor, agreement, shipment, staffActions: STAFF_DELIVERY_ACTIONS });
  if (refused) fail(refused.code, refused.message);
  const out = await fn(ctx);
  logger.info('delivery action', { action, agreementId, sub });
  return JSON.stringify(out);
};

/** A deal is booked by itself only this long after it was paid: an older one is the seller's to arrange. */
const AUTO_BOOK_WINDOW_MS = 24 * 3_600_000;
/** Whether a courier price on a deal is one Cleer can book (a courier company's), not the shop's own rider or a seller-arranged carrier. */
const bookableQuote = (provider: unknown) => typeof provider === 'string' && provider !== 'own_rider' && !provider.startsWith('manual:');

/**
 * The buyer paid for the item and for a courier: Cleer books that courier, so the seller only packs (owner, 14 Dec 2026).
 * Run by the schedule every few minutes. Each paid deal is tried once, as the seller, through the same two steps the
 * seller's own taps take (paidCourierOptions, then bookCourier), so every rule there applies: the buyer's delivery money
 * must cover the price, nothing is booked on credit, and an unclear answer from the courier goes to staff.
 * The same service the buyer chose is booked when their money still covers it; otherwise the cheapest one it covers.
 * When none is covered, or the booking is refused, the seller is told to arrange it themselves, as before.
 */
export async function autoBookPaid(nowMs = Date.now()) {
  const paid = await listAll<any>(nextToken => client.models.Agreement.agreementsByStatus({ status: 'FUNDED' }, { filter: { deliveryFeeState: { eq: 'QUOTED' } }, limit: 500, nextToken }));
  const out = { seen: 0, booked: 0, left: 0 };
  for (const a of paid) {
    if (a.status !== 'FUNDED' || a.deliveryFeeState !== 'QUOTED' || a.activeShipmentId || a.deliveryBookingState || !a.recipientId) continue;
    const fundedAt = Date.parse(a.fundedAt ?? '');
    if (!(nowMs - fundedAt >= 0 && nowMs - fundedAt <= AUTO_BOOK_WINDOW_MS)) continue;
    let provider: unknown;
    try { provider = (typeof a.deliveryQuote === 'string' ? JSON.parse(a.deliveryQuote) : a.deliveryQuote)?.provider; } catch { provider = null; }
    if (!bookableQuote(provider)) continue;
    out.seen++;
    // One try per deal: the notice is made first, and only the run that made it goes on.
    const claimed = await createActivityRecord(client, a.recipientId, 'DELIVERY', 'Booking the courier for you',
      'The buyer paid for courier delivery. Cleer is booking the courier now, so you only need to pack the order.', a.id, undefined, a.description, `auto-courier-${a.id}`).catch(() => null);
    if (!claimed) continue;
    const asSeller = async (action: string, payload: Record<string, unknown> = {}) =>
      JSON.parse(await (handler as any)({ identity: { sub: a.recipientId }, arguments: { agreementId: a.id, action, payload: JSON.stringify(payload) } }) as string);
    try {
      const options = await asSeller('paidCourierOptions');
      const covered = (options.quotes as any[]).filter(q => q.withinPaid && q.quoteToken);
      const pick = covered.find(q => q.paidService) ?? covered.sort((x, y) => x.totalNgn - y.totalNgn)[0];
      if (!pick) {
        out.left++;
        await tell(a.recipientId, 'Book the courier for this order', 'Today’s courier prices are above what the buyer paid for delivery, so Cleer did not book one. Open the order to pay the difference, or send it another way.', a);
        continue;
      }
      const { shipment } = await asSeller('bookCourier', { quoteToken: pick.quoteToken });
      out.booked++;
      await tell(a.recipientId, 'Courier booked: pack the order', `${courierName(shipment) ?? 'The courier'} will collect it from your pickup address. Pack it and open the order for the handover code. To send it another way, cancel this delivery first.`, a);
    } catch (error) {
      out.left++;
      const code = String((error as Error)?.message ?? '').split('|')[0];
      logger.warn('automatic courier booking not made', { agreementId: a.id, code });
      // A booking the courier may have taken is with staff already (BOOKING_PENDING): the seller must not book again.
      await tell(a.recipientId, code === 'BOOKING_PENDING' ? 'Courier booking is being checked' : 'Book the courier for this order',
        code === 'BOOKING_PENDING' ? 'Cleer asked the courier to collect this order and is confirming the booking. Do not book again; you will be told when it is confirmed.'
          : code === 'COURIER_NOT_SET_UP' || code === 'PICKUP_NEEDS_UPDATE' ? 'Cleer could not book the courier because your pickup address needs attention. Update it in your shop settings, then book the courier from the order.'
          : 'Cleer could not book the courier automatically. Open the order to book it, or send it another way.', a);
    }
  }
  logger.info('automatic courier booking sweep', out);
  return out;
}

/** The caller's Shipping role on the shop this order came from, and that shop's id (null when it is not a shop order). */
/** The team member sending a shop order: from a shop listing, or from a payment link of the shop's owner. */
async function shippingStaffFor(staffUserId: string, agreement: any): Promise<{ staff: any; store: string | null }> {
  let store: string | null = null;
  if (agreement.storefrontListingId) {
    const { data: listing } = await client.models.Listing.get({ id: agreement.storefrontListingId });
    if (!listing || listing.ownerId !== agreement.recipientId) return { staff: null, store: null };
    store = listing.storefrontId;
  } else {
    const { data: link } = await client.models.PaymentLink.get({ id: agreement.paymentLinkId });
    if (!link || link.ownerId !== agreement.recipientId) return { staff: null, store: null };
    const { data: [shop] } = await client.models.Storefront.storefrontByOwner({ ownerId: agreement.recipientId });
    store = shop?.id ?? null;
    if (!store) return { staff: null, store: null };
  }
  // Both roles mark orders as sent (Biz-Staff: "Manager · Packer").
  const staff = await activeStaff(client, staffUserId, store!);
  return { staff: staff && ['LISTINGS', 'SHIPPING'].includes(staff.role) ? staff : null, store };
}

/** The courier's name for people ("Fez Delivery", "Practice courier"), never an internal id like "fez" or "mock". */
const providerName = (provider: string) => courierName({ method: 'COURIER', provider, providerRef: 'quote' }) ?? 'Courier';
/** A price's name and line for people: a Shipbubble price is named by its own courier and marked "Via Shipbubble". */
const label = (q: { provider: string; serviceName: string; carrier?: string }) => quoteLabel(q, providerName(q.provider));

const seller = (c: Ctx) => { if (!isSeller(c.agreement, c.sub)) fail('FORBIDDEN', 'Only the seller can do this.'); };
const buyer = (c: Ctx) => { if (!isBuyer(c.agreement, c.sub)) fail('FORBIDDEN', 'Only the buyer can do this.'); };
const needShipment = (c: Ctx) => { if (!isActive(c.shipment)) fail('NO_SHIPMENT'); return c.shipment; };
/** Tells someone in the app. Never undoes or fails the step that was just recorded. */
const tell = (userId: string | null | undefined, heading: string, text: string, agreement: any) => userId
  ? createActivityRecord(client, userId, 'DELIVERY', heading, text, agreement.id, undefined, agreement.description).catch(() => logger.warn('delivery notice not sent', { heading }))
  : Promise.resolve();
/**
 * Which payments a courier booking used, so a cancel gives back exactly those (an earlier booking's spent money stays
 * spent). Bookings from before this was recorded fall back to the old reading: no seller debt for all of it means the
 * buyer's money was used.
 */
export function paymentsUsedBy(s: any, legacyDebt?: { amount?: number } | null) {
  if (s.paidFromHeld != null || s.paidFromTopUp != null || s.paidFromSeller != null) {
    return { held: Number(s.paidFromHeld) > 0, topUp: Number(s.paidFromTopUp) > 0, seller: Number(s.paidFromSeller) > 0 };
  }
  const buyerMoney = !legacyDebt || toKobo(legacyDebt.amount ?? 0) < toKobo(s.quotedPrice ?? 0);
  return { held: buyerMoney, topUp: buyerMoney, seller: false };
}

/**
 * Couriers to ask for prices. One whose account Cleer found empty today is left out (and logged) until staff top it up,
 * so nobody picks a price that would only be refused at the final tap.
 */
async function availableCouriers() {
  const all = enabledCouriers();
  const low = await Promise.all(all.map(cp => walletLowToday(client, cp.name)));
  const left = all.filter((_, i) => low[i]).map(cp => cp.name);
  if (left.length) logger.warn('couriers left out of prices', { couriers: left, reason: 'WALLET_LOW' });
  return all.filter((_, i) => !low[i]);
}

/** Where a courier price of `totalKobo` would be paid from, in this order: the buyer's delivery fee, their extra, the seller. */
async function courierMoney(c: Ctx, totalKobo: number) {
  const heldKobo = c.agreement.deliveryFeeState === 'QUOTED' ? toKobo(deliveryFeeOf(c.agreement)) : 0;
  const fromHeld = Math.min(totalKobo, heldKobo);
  const topUpKobo = heldKobo > 0 && totalKobo > fromHeld ? toKobo(await fundedTopUp(client, c.agreement)) : 0;
  const fromTopUp = Math.min(totalKobo - fromHeld, topUpKobo);
  const gapKobo = totalKobo - fromHeld - fromTopUp;
  const sellerKobo = gapKobo > 0 ? toKobo(await fundedSellerPayment(client, c.agreement)) : 0;
  return { heldKobo, fromHeld, topUpKobo, fromTopUp, gapKobo, sellerKobo };
}
const shortDesc = (a: any) => { const d = String(a.description ?? 'your order').trim(); return d.length > 40 ? `${d.slice(0, 39)}…` : d; };
const assertMedia = (keys: string[] | undefined) => { for (const k of keys ?? []) if (!k.startsWith('deliveries/')) fail('INVALID_MEDIA_KEY'); };

async function createShipment(c: Ctx, method: 'COURIER' | 'RIDER' | 'BUS' | 'MEETUP', extra: Record<string, any>) {
  if (isActive(c.shipment)) fail('SHIPMENT_EXISTS', 'Cancel the current delivery first.');
  // What this delivery supports is fixed now, from facts known at creation, and stored with it.
  const kind: Kind = kindOf({ method, ...extra });
  const withCode = usesHandoverCode(kind);
  const id = c.reservedShipmentId ?? await reserveDeliverySlot(client, c.agreement, c.sub);
  const code = withCode ? sixDigitCode() : null;
  const { data: s, errors } = await client.models.Shipment.create({
    id, agreementId: c.agreement.id, sellerId: c.agreement.recipientId, buyerId: c.agreement.senderId, method, kind, status: 'CREATED',
    ...(withCode ? { handoverCodeExpiresAt: handoverExpiry() } : {}),
    participants: c.agreement.participants, createdAt: new Date().toISOString(), ...extra,
  } as any);
  if (errors?.length || !s) {
    // Never leave activeShipmentId pointing at a shipment that doesn't exist: every later action would fail BOOKING_PENDING.
    if (c.reservedShipmentId) await bookingReview(client, c.agreement, id, extra.provider, extra.providerRef); // a provider booking already exists
    else await updateAgreementIf(client, { id: c.agreement.id, activeShipmentId: c.agreement.activeShipmentId ?? null, deliveryBookingState: null, lastUpdatedBy: c.sub }, { activeShipmentId: { eq: id } });
    fail('CREATE_FAILED', errors?.[0]?.message);
  }
  if (code) await setHandoverCode(client, s!.id, code, env.HANDOVER_CODE_KEY, s!.handoverCodeExpiresAt ?? handoverExpiry());
  if (!(await moveAgreement(client, c.agreement, 'IN_PROGRESS', { deliveryMethod: method, activeShipmentId: s.id, deliveryBookingState: 'COMPLETE' }, c.sub))) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
  // Only where a person takes the code at the handover is the buyer sent one (by SMS; it is also in the app). The
  // seller never sees it. Couriers that report delivery themselves, bus parcels and the seller's own waybill have none.
  if (!code) return { s, code };
  const { data: b } = await client.models.User.get({ id: c.agreement.senderId });
  const who = kind === 'MEETUP' ? 'the seller at the meetup' : kind === 'RIDER' ? 'the rider' : 'the courier';
  // The code is no longer texted on its own: a code sitting in an SMS is the one a pushy seller or rider asks for
  // before the buyer has checked anything. The buyer sees it in the app after checking, or asks for a text then.
  // So nobody reaches the door without it: an in-app notice that the code is waiting in the deal.
  await tell(c.agreement.senderId, 'Your delivery code is ready', `Open the deal in Cleer to see your code (or tap “Text me my code”). Check the item first, then give it to ${who} only.`, c.agreement);
  void b;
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
/** A mobile number in international form; one without a country code is read as Nigerian (0803… → +234803…). */
const mobileNumber = (v: unknown) => {
  const raw = String(v ?? '').replace(/[\s()-]/g, '');
  if (!raw) return undefined;
  const e164 = raw.startsWith('+') ? raw : `+234${raw.replace(/^0/, '')}`;
  return /^\+[1-9]\d{9,14}$/.test(e164) ? e164 : undefined;
};
/** An optional phone the buyer may call (bus driver, park agent). The error names the field. */
const optionalPhone = (v: unknown, field: string) => {
  if (!String(v ?? '').trim()) return undefined;
  return mobileNumber(v) ?? fail('INVALID_PHONE', `Check the ${field}, like 0803 123 4567.`);
};
const shortText = (v: unknown, max: number) => { const t = String(v ?? '').trim(); return t ? t.slice(0, max) : undefined; };

/**
 * Whether the seller (or their shop staff) may see the buyer's address now: only once paid, and only when the seller
 * carries it themselves: by hand (SELF), with their own courier (the waybill they added, or abroad with a carrier they
 * booked), or with a rider they send. Never while a Cleer courier has it (that courier gets it from the server), and
 * never for a rider the buyer ordered. Before a waybill exists, "Booked already" asks for it (ownCourierAddress).
 */
function sellerMaySeeAddress(c: Ctx) {
  if (c.role === 'BUYER' || !['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(c.agreement.status)) return false;
  if (c.agreement.deliveryChoice === 'SELF' || c.agreement.deliveryFeeState === 'SELLER_SHIPS') return true;
  if (!isActive(c.shipment)) return false;
  const kind = kindOf(c.shipment);
  return kind === 'OWN_WAYBILL' || (kind === 'RIDER' && !!c.shipment.orderedById && c.shipment.orderedById === sellerOfDeal(c.agreement));
}
/** One staff case per courier booking the seller asks Cleer to cancel, however often they tap. */
const cancelCaseId = (s: any) => `CANCEL-COURIER-${s.id}`;
/** The bus companies the app lists. Each has park agents, so their number is required; any other bus gives the driver's. */
export const LISTED_BUS_COMPANIES = ['GUO', 'ABC', 'Chisco', 'Peace Mass', 'God is Good', 'Young Shall Grow', 'Libra', 'Efex', 'Ifesinachi', 'Cross Country', 'Okeyson'];
const isListedBus = (name: unknown) => LISTED_BUS_COMPANIES.some(n => n.toLowerCase() === String(name ?? '').trim().toLowerCase());
/**
 * Release holds the buyer's "I received it" answers: ones placed only because they were silent, ones from a delivery
 * that failed before this one reached them, and a problem they reported themselves on this delivery (not one the
 * seller reported). Disputes, staff, risk and review holds stay until they are decided.
 */
function holdBuyerAnswers(reason: string | null | undefined, events: any[]) {
  if (!reason) return false;
  if (['SILENT_BUYER_WEAK_PROOF', 'COURIER_UNREACHABLE', 'DELIVERY_FAILED', 'COURIER_FAILED'].includes(reason)) return true;
  if (reason !== 'DELIVERY_ISSUE') return false;
  const reports = events.filter(e => e.type === 'ISSUE' && ['BUYER_APP', 'SELLER_APP'].includes(e.source) && e.note !== 'Wrong delivery code entered');
  return reports.some(e => e.source === 'BUYER_APP') && !reports.some(e => e.source === 'SELLER_APP');
}

const ACTIONS: Record<string, (c: Ctx) => Promise<any>> = {
  async get(c) {
    const topUp = await currentTopUp(client, c.agreement);
    // Shown to both sides: the buyer pays it, the seller waits for it.
    const deliveryTopUp = topUp && !['CANCELLED', 'REJECTED'].includes(topUp.status!) ? { id: topUp.id, amount: topUp.amount, status: topUp.status, description: topUp.description } : null;
    // What the buyer paid for a courier and is still held for one. Shop staff can't read the deal, so it is given here.
    const paidDeliveryFee = c.agreement.deliveryFeeState === 'QUOTED' ? deliveryFeeOf(c.agreement) : 0;
    // The seller's own payment towards a courier: only they see it (staff act for them).
    const sp = c.role !== 'BUYER' ? await currentSellerPayment(client, c.agreement) : null;
    // paidTotal: all the seller's payments not yet used by a booking (a second one covers only a further price rise).
    const sellerPayment = sp && !['CANCELLED', 'REJECTED'].includes(sp.status!) ? { id: sp.id, amount: sp.amount, status: sp.status, used: !!c.agreement.deliverySellerPaymentUsed, paidTotal: await fundedSellerPayment(client, c.agreement) } : null;
    // What this caller may do now. The app draws its buttons from this list and nothing else.
    const allowed = allowedActions({ role: c.role, actor: c.sub, agreement: c.agreement, shipment: c.shipment, staffActions: STAFF_DELIVERY_ACTIONS });
    // Changing the address after paying is once only (shared/paid-address-change.ts): not offered again.
    const actions = allowed.includes('changeAddress') && await paidAddressChanged(client, c.agreement.id) ? allowed.filter(a => a !== 'changeAddress') : allowed;
    const agreementStatus = c.agreement.status;
    const buyerAddress = sellerMaySeeAddress(c) ? openAddress(env.HANDOVER_CODE_KEY, c.agreement.deliveryDropoff) : null;
    // Seller's "Paid & locked" card: when Cleer confirmed the payment, and whether the number on the address is one
    // Cleer checked (the buyer's verified account number, or a guest's texted-code number). Never sent to the buyer.
    const buyerId = c.agreement.senderId as string | null | undefined;
    const buyerPhoneOk = buyerAddress && buyerId ? buyerPhoneChecked((buyerAddress as any).phone, {
      isGuest: buyerId.startsWith('guest-'), invitedPhone: (c.agreement as any).invitedPhone,
      account: buyerId.startsWith('guest-') ? null : (await client.models.User.get({ id: buyerId }).catch(() => ({ data: null }))).data as any,
    }) : false;
    const paidLocked = c.role !== 'BUYER' ? { fundedAt: (c.agreement as any).fundedAt ?? null, buyerPhoneChecked: buyerPhoneOk } : {};
    const deliveryArea = c.agreement.deliveryDropoffArea ?? null;
    // Whether the buyer gave Cleer their address (it is used for couriers and riders without the seller typing it).
    // Shop staff can't read the deal, so they are told here.
    const addressHeld = !!c.agreement.deliveryDropoff;
    // Shop staff fill in the shop's own pickup address for a rider, not one saved on their personal account.
    const shopPickup = c.role === 'STAFF' ? (await pickupForAgreement(c.agreement).catch(() => null))?.address ?? null : undefined;
    // Release is on hold (a dispute, a report, a review): the screen says the money waits for Cleer's check, not that it is paid.
    const releaseHeld = !!(c.agreement.autoReleaseBlocked || c.agreement.payoutHold);
    // A courier booking Cleer could not confirm: staff are checking it with the courier, so nobody books again.
    // At the door (shared/door-outcome.ts): the item list the buyer can tick, a split already made, and the refusal rule.
    const door = doorView(c.agreement);
    // When the buyer asked for it (as soon as possible, or a day and time window), for both sides to see.
    const deliveryWhen = deliveryWhenOf(c.agreement);
    // "Call the rider through Cleer" needs a call that hides both numbers. The voice provider can only play Cleer's
    // own message to the rider today (callRider), so the app keeps that button hidden until this is true.
    const riderCallBridge = false;
    if (!c.shipment) return { shipment: null, events: [], bookingPending: !!c.agreement.activeShipmentId, deliveryTopUp, paidDeliveryFee, sellerPayment, actions, agreementStatus, buyerAddress, deliveryArea, addressHeld, releaseHeld, shopPickup, deliveryWhen, riderCallBridge, ...paidLocked, ...door };
    const kind = kindOf(c.shipment);
    const about = { kind, proof: proofOf(kind), usesHandoverCode: usesHandoverCode(kind), courierName: courierName(c.shipment) };
    const events = await listAll<any>(nextToken => client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: c.shipment.id }, { sortDirection: 'ASC', nextToken }));
    const fee = c.shipment.riderFeeAgreementId && c.shipment.orderedById === c.sub ? (await client.models.Agreement.get({id:c.shipment.riderFeeAgreementId})).data : null;
    // Never send code hashes to either side: an old unkeyed six-digit hash can be reversed in seconds.
    const { handoverCodeHash: _h, pickupCodeHash: _p, ...shipment } = c.shipment as any;
    // The seller's pickup code, for them (or their shop staff) to show the rider. Never to the buyer.
    const pickupCode = c.role !== 'BUYER' && kind === 'RIDER' && ['BOOKED', 'RETURNING'].includes(c.shipment.status) && isActive(c.shipment) ? await pickupCodeFor(client, c.shipment, env.HANDOVER_CODE_KEY) : null;
    // The seller already asked Cleer to cancel this courier: say so instead of offering it again.
    const cancelRequested = kind === 'COURIER_BOOKED' && c.role !== 'BUYER' && !!(await client.models.ExceptionCase.get({ id: cancelCaseId(c.shipment) })).data;
    const shown = cancelRequested ? actions.filter(a => a !== 'askCancelCourier') : actions;
    // The courier has gone quiet on a parcel in transit: both sides see when it last moved and that Cleer is chasing it.
    const courierQuietAt = courierQuietSince(c.agreement, c.shipment, events);
    // "verified" next to the rider's name only when Cleer checked their identity (rider-payee.ts: NIN and selfie).
    const riderVerified = kind === 'RIDER' && !!c.shipment.riderUserId
      ? !!((await client.models.User.get({ id: c.shipment.riderUserId }).catch(() => ({ data: null }))).data as any)?.ninVerifiedAt : false;
    return { shipment: { ...shipment, kind }, events, ...about, actions: shown, agreementStatus, courierQuietAt, deliveryWhen, riderCallBridge, canExtendInspection: canExtendInspection(c, events), deliveryTopUp, paidDeliveryFee, sellerPayment, buyerAddress, deliveryArea, addressHeld, releaseHeld, pickupCode, cancelRequested, shopPickup, ...paidLocked, ...door, riderVerified,
      // Only the one who ordered the rider sees the fee, and only a yes/no about the rider's bank, once delivered.
      riderPayment: fee ? {id:fee.id,amount:fee.amount,status:fee.status,payerId:fee.senderId,fromHeld:paidFromHeld(fee),
        waitingForRiderBank: ['DELIVERED','CONFIRMED','RETURNED'].includes(c.shipment.status) && needsRiderBank(fee) && BANK_OPEN.includes(fee.status ?? "")} : null };
  },
  async extendInspection(c) {
    buyer(c);
    const s = needShipment(c);
    const events = await listAll<any>(nextToken => client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: s.id }, { nextToken }));
    if (!canExtendInspection(c, events)) fail('INSPECTION_EXTENSION_UNAVAILABLE', 'This inspection deadline cannot be extended.');
    const now = new Date().toISOString();
    // One extension, as long as the check itself and never more than a day: 1 hour after a handover code, 24 hours otherwise.
    const extraMs = Math.min(86_400_000, (Number(c.agreement.inspectionWindowSec) > 0 ? Number(c.agreement.inspectionWindowSec) : 86_400) * 1000);
    const releaseEligibleAt = new Date(Date.parse(c.agreement.releaseEligibleAt) + extraMs).toISOString();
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
    // Checked now, the same way as everywhere else an address is saved or priced, so a booking is never refused for it
    // later. With no phone typed, each person's own Cleer number is used (the seller never sees the buyer's).
    const [{ data: sellerUser }, { data: buyerUser }] = await Promise.all([client.models.User.get({ id: c.sub }), client.models.User.get({ id: c.agreement.senderId })]);
    const pickup = courierPlace(c.p.pickup, { role: 'PICKUP', phoneFallback: sellerUser?.phoneNumber });
    // Where the buyer paid for the courier to go is fixed: the seller can't send a buyer-paid courier anywhere else.
    // The address the buyer gave at the start (buyer-only on the deal) is used whenever there is one, so the seller
    // never needs it and the token they get back carries the area only.
    const paidDropoff = c.agreement.deliveryFeeState === 'QUOTED' ? paidQuoteOf(c.agreement)?.dropoff : null;
    const held = paidDropoff ?? openAddress(env.HANDOVER_CODE_KEY, c.agreement.deliveryDropoff);
    const raw = held ?? c.p.dropoff;
    const dropoff = dropoffPlace(raw, { abroad: !!raw?.country && raw.country !== 'NG', phoneFallback: buyerUser?.phoneNumber });
    const bound = held ? sealDropoff(env.HANDOVER_CODE_KEY, dropoff) : { dropoff };
    const weightKg = Math.min(50, Math.max(0.1, Number(c.p.weightKg) || 1));
    const dimensions = c.p.dimensions;
    if (dimensions != null &&
        [dimensions.length, dimensions.width, dimensions.height].some(value =>
          typeof value !== 'number' || !Number.isFinite(value) || value < 1 || value > 200)) {
      fail('INVALID_DIMENSIONS', 'Enter the parcel length, width and height in centimetres, between 1 and 200.');
    }
    const parcel = dimensions && { length: dimensions.length, width: dimensions.width, height: dimensions.height };
    const couriers = await availableCouriers();
    // The goods' value, not the deal amount (which includes any delivery fee already on it).
    const itemValue = itemAmountOf(c.agreement);
    const results = await Promise.allSettled(couriers.map(cp => cp.quote(pickup, dropoff, weightKg, itemValue, parcel)));
    logCourierFailures(couriers, results);
    const routed = routeQuotes({
      quotes: results.flatMap(r => r.status === 'fulfilled' ? r.value : []).filter(q => Number.isFinite(q.price) && q.price > 0),
      capabilities: name => couriers.find(cp => cp.name === name)?.capabilities,
      valueNgn: itemValue, deliveryClass: deliveryClassOf(c.agreement), sort: parseSort(c.p.sort), unknownCapNgn: unknownCapFrom(),
      optionalCover: c.p.withCover === true, markupNgn: deliveryMarkupFrom(),
    });
    // Each quote is bound to this agreement, seller, price and these addresses; booking uses only the signed values.
    const quotes = routed.quotes.map(q => ({ ...q, ...label(q), quoteToken: signQuote(env.HANDOVER_CODE_KEY, { a: c.agreement.id, s: c.sub, provider: q.provider, quoteId: q.quoteId, price: q.price, cover: q.coverNgn, markup: q.markupNgn, pickup, ...bound, svc: q.serviceName, w: weightKg, v: itemValue, ...(parcel ? { dm: parcel } : {}) }, q.expiresAt) }));
    return { quotes, hidden: routed.hidden, deliveryClass: deliveryClassOf(c.agreement), unavailable: results.filter(r => r.status === 'rejected').length };
  },
  /** The buyer already paid for delivery: today's prices for the same route, marked by whether the held fee covers them. */
  async paidCourierOptions(c) {
    seller(c);
    const paid = deliveryFeeOf(c.agreement), chosen = paidQuoteOf(c.agreement);
    if (!paid || !chosen || c.agreement.deliveryFeeState !== 'QUOTED') fail('NO_PAID_DELIVERY', 'The buyer has not paid for courier delivery on this deal.');
    const stored = await pickupForAgreement(c.agreement);
    if (!stored) fail('COURIER_NOT_SET_UP', 'Add your pickup address in your shop settings first.');
    // Addresses saved before today's checks are checked again now, so a booking is never refused for them at the end.
    // The seller fixes their own pickup; the buyer's delivery phone falls back to their own Cleer number.
    const [{ data: sellerUser }, { data: buyerUser }] = await Promise.all([client.models.User.get({ id: c.agreement.recipientId }), client.models.User.get({ id: c.agreement.senderId })]);
    const pickup = courierPlace(stored, { role: 'PICKUP', phoneFallback: sellerUser?.phoneNumber, code: 'PICKUP_NEEDS_UPDATE' });
    let paidDropoff: any;
    try { paidDropoff = dropoffPlace(chosen!.dropoff, { abroad: !!chosen!.dropoff?.country && chosen!.dropoff.country !== 'NG', phoneFallback: buyerUser?.phoneNumber }); }
    catch { fail('BUYER_DETAILS_NEEDED', 'Couriers cannot use the buyer’s delivery details (they need a street, a state and a Nigerian phone number). Message the buyer in the chat, then send it another way, or ask Cleer support to update them.'); }
    chosen!.dropoff = paidDropoff;
    const couriers = await availableCouriers();
    const item = itemAmountOf(c.agreement);
    const results = await Promise.allSettled(couriers.map(cp => cp.quote(pickup!, chosen!.dropoff, chosen!.weightKg, item, chosen!.dims)));
    logCourierFailures(couriers, results);
    const routed = routeQuotes({
      quotes: results.flatMap(r => r.status === 'fulfilled' ? r.value : []).filter(q => Number.isFinite(q.price) && q.price > 0),
      capabilities: name => couriers.find(cp => cp.name === name)?.capabilities,
      valueNgn: item, deliveryClass: deliveryClassOf(c.agreement), sort: parseSort(c.p.sort), unknownCapNgn: unknownCapFrom(),
      optionalCover: (chosen!.cover ?? 0) > 0, markupNgn: deliveryMarkupFrom(),
    });
    const quotes = routed.quotes.map(q => ({ ...q, ...label(q),
      withinPaid: toKobo(q.totalNgn) <= toKobo(paid), paidService: q.provider === chosen!.provider && q.serviceName === chosen!.service,
      quoteToken: signQuote(env.HANDOVER_CODE_KEY, { a: c.agreement.id, s: c.sub, provider: q.provider, quoteId: q.quoteId, price: q.price, cover: q.coverNgn, markup: q.markupNgn, pickup: pickup!, ...sealDropoff(env.HANDOVER_CODE_KEY, chosen!.dropoff), svc: q.serviceName, w: chosen!.weightKg, v: item, ...(chosen!.dims ? { dm: chosen!.dims } : {}) }, q.expiresAt) }));
    return { paid, service: chosen.service, provider: chosen.provider, quotes, unavailable: results.filter(r => r.status === 'rejected').length };
  },
  /** The buyer won't pay an extra delivery amount the seller asked for under the earlier rule: the request ends. */
  async declineTopUp(c) {
    buyer(c);
    await declineTopUpRequest(client, c.agreement, c.sub);
    await tell(c.agreement.recipientId, 'The buyer declined the extra cost', 'The buyer won’t pay the extra courier cost. Book an option their payment covers, pay the difference yourself, or deliver it another way.', c.agreement);
    return { ok: true };
  },
  /**
   * The delivery price is fixed for the buyer once they pay (owner decision): when a courier costs more on the day, the
   * seller pays the difference or picks another courier, and can no longer ask the buyer for it. Only new requests are
   * refused here. A request made before this rule stays open: the buyer can still pay or decline it, and money they
   * already added is still used and returned as before (see shared/delivery-topup.ts).
   */
  async requestTopUp(c) {
    seller(c);
    fail('DELIVERY_PRICE_FIXED', 'The delivery price was fixed for the buyer. Pay the difference or choose another courier.');
  },
  /**
   * The courier costs more than the buyer paid for delivery (or they paid nothing for it): the seller pays the
   * difference into Cleer first. Cleer never books a courier on credit.
   */
  async requestSellerPayment(c) {
    const { provider, price, cover = 0, markup = 0 } = verifyQuote(env.HANDOVER_CODE_KEY, c.p.quoteToken, c.agreement.id, c.sub);
    const { gapKobo } = await courierMoney(c, toKobo(price) + toKobo(cover) + toKobo(markup));
    if (gapKobo <= 0) fail('NO_PAYMENT_NEEDED', 'What the buyer paid already covers this courier. Book it.');
    const tu = await currentTopUp(client, c.agreement);
    if (tu && tu.status === 'AWAITING_FUNDING') fail('ALREADY_COVERING', 'You’ve asked the buyer to pay the extra courier cost. Wait for their answer before paying it yourself.');
    const p = await requestSellerPayment(client, c.agreement, c.sub, fromKobo(gapKobo), courierName({ method: 'COURIER', provider, providerRef: 'quote' }) ?? 'courier');
    return { sellerPayment: { id: p.id, amount: p.amount, status: p.status, used: false } };
  },
  // Edge-Del-Return: "Book the return" (shared/return-shipping.ts). The buyer asks; once the seller has paid for it,
  // either side asking books it (the courier sweep books it too).
  async bookReturn(c) {
    if (c.role === 'STAFF') fail('FORBIDDEN');
    const d = c.agreement.activeDisputeId ? (await client.models.Dispute.get({ id: c.agreement.activeDisputeId })).data : null;
    if (!d) fail('NOT_AVAILABLE', 'There is no return to book on this case.');
    if (!isSeller(c.agreement, c.sub) && c.agreement.senderId !== c.sub) fail('FORBIDDEN');
    if (isSeller(c.agreement, c.sub) && d!.returnState !== 'WAITING_FOR_SELLER') fail('NOT_AVAILABLE', 'The buyer books the return.');
    return { return: await bookReturn(client, env.HANDOVER_CODE_KEY, c.agreement, d, c.sub) };
  },
  async attachInternationalTracking(c) {
    return addSellerTracking(c, false);
  },
  async attachDomesticTracking(c) {
    return addSellerTracking(c, true);
  },
  /**
   * "Booked already": the seller sends it with their own courier (GIG, Kwik…) and needs where it goes, and the buyer's
   * phone, before they have a waybill. The gate allows it only on a paid deal with no delivery under way, so never
   * while a Cleer courier or a rider the buyer ordered has it. Each look is logged.
   */
  async ownCourierAddress(c) {
    const to = openAddress(env.HANDOVER_CODE_KEY, c.agreement.deliveryDropoff);
    logger.info('buyer address shown for own courier', { agreementId: c.agreement.id, actor: c.sub, role: c.role, found: !!to });
    return { buyerAddress: to };
  },
  async bookCourier(c) {
    seller(c);
    // Reject an existing delivery before making a chargeable provider call.
    // Same rule as createShipment: a CREATED shipment (e.g. a rider awaiting their fee) must be cancelled first.
    if (isActive(c.shipment)) fail('SHIPMENT_EXISTS', 'Cancel the current delivery first.');
    const signed = verifyQuote(env.HANDOVER_CODE_KEY, c.p.quoteToken, c.agreement.id, c.sub, Date.now(), true);
    const { provider, pickup, dropoff: signedDropoff, dh, cover = 0, markup = 0 } = signed;
    let { quoteId, price } = signed;
    // A price for the buyer's own address names it only by hash: the full address comes from the deal, never the seller.
    let dropoff = signedDropoff;
    if (dh) {
      const full = paidQuoteOf(c.agreement)?.dropoff ?? openAddress(env.HANDOVER_CODE_KEY, c.agreement.deliveryDropoff);
      if (!full || dropoffHash(env.HANDOVER_CODE_KEY, full) !== dh) fail('QUOTE_EXPIRED', 'The buyer’s delivery address changed. Get prices again.');
      dropoff = full!;
    }
    const cp = courierByName(provider);
    // Cover is only ever priced for couriers whose adapter buys it (coverOptions); never book without it once charged.
    if (cover > 0 && !cp.capabilities?.coverOptions?.length) fail('QUOTE_INVALID', 'Get prices again before booking.');
    // Someone has already paid the courier's whole price into Cleer before it is booked: the buyer's delivery fee, any
    // extra the buyer added, and the seller's own payment for the rest. Cleer never books a courier on credit.
    // The price ran out while the seller paid a difference: ask the same courier service again. The same or lower and it
    // books (any part not needed goes back to whoever paid it at the end; never credit); higher and nothing is booked.
    if (signed.expired) ({ quoteId, price } = await requoteSame(signed, dropoff, cp, itemAmountOf(c.agreement)));
    const totalKobo = toKobo(price) + toKobo(cover) + toKobo(markup);
    const money = await courierMoney(c, totalKobo);
    if (money.gapKobo > money.sellerKobo) {
      const owed = fromKobo(money.gapKobo).toLocaleString('en-NG');
      fail(money.sellerKobo > 0 ? 'SELLER_PAYMENT_TOO_SMALL' : 'DELIVERY_PAYMENT_REQUIRED', money.sellerKobo > 0
        ? `The price went up: your ₦${fromKobo(money.sellerKobo).toLocaleString('en-NG')} covers part of it. Pay the ₦${fromKobo(money.gapKobo - money.sellerKobo).toLocaleString('en-NG')} difference to book it, or pick an option it covers.`
        : money.heldKobo + money.topUpKobo > 0
          ? `This costs ₦${owed} more than the buyer paid for delivery. Pay ₦${owed} to book it, or pick another option.`
          : `Delivery costs ₦${owed}. Pay it to book the courier.`);
    }
    // Numbers the form did not give come from the two accounts, when they are Nigerian.
    if (!pickup.phone || !dropoff.phone) {
      const [{ data: sellerUser }, { data: buyerUser }] = await Promise.all([client.models.User.get({ id: c.sub }), client.models.User.get({ id: c.agreement.senderId })]);
      if (!pickup.phone) { const own = nigerianPhone(sellerUser?.phoneNumber); if (own) pickup.phone = own; }
      if (!dropoff.phone) { const own = nigerianPhone(buyerUser?.phoneNumber); if (own) dropoff.phone = own; }
      if (!dropoff.phone) fail('INVALID_PHONE', "Enter the buyer's Nigerian phone number for the courier, like 0803 123 4567, then get prices again.");
    }
    // The payer is recorded in the same write that reserves the booking. A clear refusal undoes it; an unclear answer
    // keeps it (the money may be spent) until staff check with the courier.
    const payer: Record<string, unknown> = {
      ...(money.fromHeld > 0 ? { deliveryFeeState: 'BOOKED', deliveryBookedPrice: fromKobo(money.fromHeld) } : {}),
      ...(money.fromTopUp > 0 ? { deliveryTopUpUsed: true } : {}),
      ...(money.gapKobo > 0 ? { deliverySellerPaymentUsed: true } : {}),
    };
    const unpay: Record<string, unknown> = {
      ...(money.fromHeld > 0 ? { deliveryFeeState: c.agreement.deliveryFeeState, deliveryBookedPrice: c.agreement.deliveryBookedPrice ?? null } : {}),
      ...(money.fromTopUp > 0 ? { deliveryTopUpUsed: false } : {}),
      ...(money.gapKobo > 0 ? { deliverySellerPaymentUsed: false } : {}),
    };
    c.reservedShipmentId = await reserveDeliverySlot(client, c.agreement, c.sub, payer);
    let bk;
    try { bk = await cp.book(quoteId, pickup, dropoff, { agreementId: c.agreement.id, description: c.agreement.description, ...(cover > 0 ? { coverNgn: cover } : {}) }); }
    catch (e) {
      const name = (e as Error)?.name, reason = String((e as Error)?.message ?? e).slice(0, 200);
      logger.warn('courier booking failed', { provider, kind: name, reason });
      // The courier said no, so nothing was booked and nobody owes anything: free the slot and say why.
      if (name === 'COURIER_REJECTED' || name === 'COURIER_WALLET_LOW') {
        await releaseDeliverySlot(client, c.agreement, c.reservedShipmentId, c.sub, unpay);
        if (name === 'COURIER_WALLET_LOW') {
          await courierWalletLow(client, provider, c.agreement.id);
          fail('COURIER_UNAVAILABLE', 'This courier is not taking bookings right now. Choose another courier or another way to send it.');
        }
        // The courier's own reason is for the log above, not for the seller: it is often a raw system message.
        fail('COURIER_REJECTED', 'This courier can’t take this delivery. Choose another courier.');
      }
      // Anything else (a timeout, a broken reply) may or may not have booked: hold the slot until staff check with the courier.
      await bookingReview(client, c.agreement, c.reservedShipmentId, provider);
      fail('BOOKING_PENDING', 'Booking confirmation is pending review. Do not book again.');
    }
    // A confirmed provider booking has spent the extra payments even if the deal enters dispute before shipment creation.
    const saved = await (async () => {
      try {
        if (money.fromTopUp > 0) await useTopUp(client, c.agreement, fromKobo(money.fromTopUp));
        if (money.gapKobo > 0) await spendSellerPayment(client, c.agreement, fromKobo(money.gapKobo));
        const { s } = await createShipment(c, 'COURIER', { provider, providerRef: bk.providerRef, trackingUrl: bk.trackingUrl, eta: bk.eta, quotedPrice: fromKobo(toKobo(price) + toKobo(cover) + toKobo(markup)), pickup: savedPlace(pickup), dropoff: dh ? savedPlace(signedDropoff) : savedPlace(dropoff), status: 'BOOKED',
          paidFromHeld: fromKobo(money.fromHeld), paidFromTopUp: fromKobo(money.fromTopUp), paidFromSeller: fromKobo(money.gapKobo) });
        await appendDeliveryEvent(client, s, { type: 'BOOKED', source: 'COURIER_API', actorId: c.sub, note: `${courierName({ method: 'COURIER', provider, providerRef: bk.providerRef }) ?? 'Courier'} · ${bk.providerRef}` });
        return s;
      } catch (error) {
        logger.error('Confirmed courier booking could not be recorded', { provider, providerRef: bk.providerRef, agreementId: c.agreement.id, error });
        await bookingReview(client, c.agreement, c.reservedShipmentId!, provider, bk.providerRef);
        fail('BOOKING_PENDING', 'The courier accepted this delivery. Cleer is checking the booking. Do not book again.');
      }
    })();
    const s = saved!;
    await recordPacking(c, s);
    await notifyBuyer(c, 'Courier booked', `${courierName(s)} is collecting your item from the seller. Follow it in Cleer. When it arrives, check it and confirm in the app.`);
    return { shipment: s };
  },

  // ---------- RIDER (basic phone, USSD/SMS/voice) ----------
  async assignRider(c) {
    // The rider is texted and called on it. A number without a country code is read as Nigerian.
    const riderPhone = mobileNumber(c.p.phone) ?? fail('INVALID_PHONE', 'Check the rider’s phone number, like 0803 123 4567.');
    // Fee through Cleer is optional: a rider on a basic phone can't accept it online, so the requester may pay them directly.
    const payThroughCleer = c.p.feeAmount != null && c.p.feeAmount !== '' && Number(c.p.feeAmount) !== 0;
    // A fee through Cleer is the shop owner's money: their staff send riders paid directly.
    if (payThroughCleer && c.role === 'STAFF') fail('FORBIDDEN', 'Only the shop owner can pay a rider through Cleer. Pay the rider directly.');
    // A rider with nowhere to go: when Cleer doesn't hold the buyer's address, the seller sending the rider gives it.
    if (isSeller(c.agreement, c.sub) && !c.agreement.deliveryDropoff && !riderDropoff(c.p.dropoff)?.address) fail('DROPOFF_REQUIRED', 'Enter the buyer’s delivery address so the rider knows where to go.');
    if (!payThroughCleer) {
      if (!isSeller(c.agreement, c.sub)) fail('FORBIDDEN', 'Only the seller can assign a rider without a Cleer fee.');
      const riderPhoneType = phoneTypeOf(c.p.phoneType), lang = riderLang(c.p.lang);
      const { s } = await createShipment(c, 'RIDER', { riderName: c.p.name, riderPhone, riderRef: riderRef(), riderPhoneType, riderLang: lang, pickup: await riderPickup(c), dropoff: riderDropoff(c.p.dropoff), status: 'BOOKED', orderedById: c.sub });
      await appendDeliveryEvent(client, s, { type: 'RIDER_ASSIGNED', source: 'SELLER_APP', actorId: c.sub, note: `${c.p.name ?? ''} ${riderPhone.slice(0, 7)}***`.trim() });
      // The seller's pickup code exists from the start, so every rider (link, USSD, SMS or voice) must collect with it.
      await ensurePickupCode(client, s, env.HANDOVER_CODE_KEY);
      await rememberRider(c.sub, { name: c.p.name, phone: riderPhone, phoneType: riderPhoneType, lang });
      await recordPacking(c, s);
      if (c.p.riderPhotoKey) { assertMedia([c.p.riderPhotoKey]); await appendDeliveryEvent(client, s, { type: 'RIDER_PHOTO', source: 'SELLER_APP', actorId: c.sub, mediaKeys: [c.p.riderPhotoKey], lat: c.p.lat, lng: c.p.lng }); }
      const link = await issueRiderLink(s);
      // A smartphone gets one short text with the link; a basic phone gets the USSD steps; a rider who can't read gets a call.
      const { data: me } = await client.models.User.get({ id: c.sub });
      const sellerName = String(me?.firstName ?? '').trim(), area = shortPlace((s as any).pickup?.address) ?? (c.agreement.deliveryPickup ? storedPlace(c.agreement.deliveryPickup)?.state ?? undefined : undefined);
      const text = riderPhoneType === 'SMART'
        ? riderText(lang, 'first', { ref: s.riderRef ?? '', seller: sellerName, area, link })
        : riderText(lang, 'basic', { ref: s.riderRef ?? '', seller: sellerName, area, ussd: ussdCode(), link });
      const notificationSent = await bestEffortSms(riderPhone, text);
      const whatsappSent = riderPhoneType === 'SMART' && await bestEffortRiderWhatsApp(riderPhone, c.p.name, s.riderRef ?? '', `Open ${link} to update this delivery and share your location.`);
      if (riderPhoneType === 'VOICE') {
        await getMessaging().callWithMessage(riderPhone, riderText(lang, 'voice', { ref: s.riderRef ?? '' }))
          .catch(() => logger.warn('Rider voice call unavailable'));
      }
      await notifyBuyer(c, 'Rider assigned', `${c.p.name ?? 'A rider'} is bringing your item. Check it before you share your delivery code.`);
      return { shipment: s, riderLink: link, notificationSent, whatsappSent, riderPayment: null };
    }
    const feeAmount = Number(c.p.feeAmount);
    if (!Number.isFinite(feeAmount) || feeAmount < 100 || c.p.acceptFee !== true) fail('FEE_ACCEPTANCE_REQUIRED', 'Accept the delivery fee (minimum ₦100).');
    // Accepting a fee through Cleer needs a smartphone once (ID and bank). A basic-phone rider is paid directly instead.
    if (phoneTypeOf(c.p.phoneType) !== 'SMART') fail('BASIC_PHONE_PAY_OUTSIDE', 'A rider on a basic phone can’t accept a fee through Cleer. Pay them directly, or choose a rider with a smartphone.');
    if (c.agreement.currency !== 'NGN') fail('UNSUPPORTED_CURRENCY');
    const payeeId = await riderPayee(client, riderPhone, c.p.riderUserId);
    if (payeeId === c.sub) fail('SELF_PAYMENT');
    // The buyer already paid for delivery and no courier was booked with it: the seller's rider is paid from that money,
    // up to that amount. The seller pays nothing more; what the rider doesn't need goes back to the buyer.
    const held = isSeller(c.agreement, c.sub) ? heldForRider(c.agreement) : 0, fromHeld = held > 0;
    if (fromHeld && toKobo(feeAmount) > toKobo(held)) fail('RIDER_FEE_OVER_HELD', `The buyer paid ${naira(held)} for delivery, so your rider’s fee can be at most ${naira(held)}.`);
    let s = c.shipment;
    if (isActive(s)) {
      // Retrying the same assignment (for example after a timeout) completes it; anything else is a second delivery.
      if (s.status !== 'CREATED' || s.method !== 'RIDER' || s.orderedById !== c.sub || s.riderPhone !== riderPhone || s.riderFeeAmount !== feeAmount) fail('SHIPMENT_EXISTS');
    } else {
      const ref = riderRef();
      const created = await createShipment(c, 'RIDER', { riderName: c.p.name, riderPhone, riderRef: ref, riderPhoneType: phoneTypeOf(c.p.phoneType), riderLang: riderLang(c.p.lang), pickup: await riderPickup(c), dropoff: riderDropoff(c.p.dropoff),
        status: 'CREATED', orderedById: c.sub, riderUserId: payeeId, riderFeeAmount: feeAmount });
      s = created.s;
      await appendDeliveryEvent(client, s, { type: 'RIDER_ASSIGNED', source: isSeller(c.agreement, c.sub) ? 'SELLER_APP' : 'BUYER_APP', actorId: c.sub, note: `${c.p.name ?? ''} ${riderPhone.slice(0, 7)}***`.trim() });
      if (isSeller(c.agreement, c.sub)) await recordPacking(c, s);
    }
    const fee = await createRiderFee(client, c.agreement, s, c.sub, feeAmount, true, payeeId, { fromHeld });
    const saved = await client.models.Shipment.update({ id:s.id, riderFeeAgreementId:fee.id });
    if (saved.errors?.length || !saved.data) fail('FEE_CREATE_FAILED');
    s = saved.data;
    const link = await issueRiderLink(s);
    const notificationSent = await bestEffortSms(riderPhone, riderText(s.riderLang, 'fee', { ref: s.riderRef ?? '', fee: naira(feeAmount), link }));
    if (isSeller(c.agreement, c.sub)) await rememberRider(c.sub, { name: c.p.name, phone: riderPhone, phoneType: 'SMART', lang: riderLang(c.p.lang) });
    if (fromHeld) {
      const back = fromKobo(toKobo(held) - toKobo(feeAmount));
      await tell(c.agreement.senderId, 'Rider assigned', `${c.p.name ?? 'A rider'} will bring your item. Their ${naira(feeAmount)} fee comes from the ${naira(held)} you paid for delivery${back > 0 ? `, and ${naira(back)} comes back to you when the deal completes` : ''}. Check the item before you share your delivery code.`, c.agreement);
    } else if (isSeller(c.agreement, c.sub)) await tell(c.agreement.senderId, 'Rider assigned', `${c.p.name ?? 'A rider'} will bring your item once their fee is paid. Check it before you share your delivery code.`, c.agreement);
    else await tell(c.agreement.recipientId, 'Buyer ordered a rider', `The buyer ordered ${c.p.name ?? 'a rider'} to collect the item from you once the rider's fee is paid.`, c.agreement);
    const whatsappSent = await bestEffortRiderWhatsApp(riderPhone, c.p.name, s.riderRef ?? '', `Review and accept your ₦${feeAmount} fee and update this delivery: ${link}`);
    return { shipment:s, riderLink:link, notificationSent, whatsappSent, // The fee is always created with the requester as payer (createRiderFee refuses anything else), so say so directly:
      // the stored record's sender did not always come back in this reply.
      riderPayment:{id:fee.id,amount:fee.amount ?? feeAmount,status:fee.status,payerId:c.sub,fromHeld} };
  },
  async shareRiderLink(c) {
    const s = needShipment(c);
    if (s.method !== 'RIDER' || (s.orderedById ?? c.agreement.recipientId) !== c.sub) fail('FORBIDDEN');
    return {riderLink:await issueRiderLink(s),notificationSent:false};
  },
  // The rider's page shows this address with a map button. The seller can add or correct it until pickup.
  async setRiderPickup(c) {
    const s = needShipment(c);
    const pickup = riderDropoff(c.p.pickup) ?? fail('INVALID_ADDRESS', 'Enter where the rider collects the parcel.');
    const r = await client.models.Shipment.update({ id: s.id, pickup } as any);
    if (r.errors?.length || !r.data) fail('UPDATE_FAILED');
    return { shipment: r.data };
  },
  // Where the rider delivers, when Cleer doesn't hold the buyer's own address. The sender can add or correct it until delivery.
  async setRiderDropoff(c) {
    const s = needShipment(c);
    if (s.method !== 'RIDER' || (s.orderedById ?? c.agreement.recipientId) !== c.sub) fail('FORBIDDEN');
    if (!['CREATED', 'BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY', 'ISSUE'].includes(s.status)) fail('INVALID_STEP', 'This delivery has already finished.');
    const dropoff = riderDropoff(c.p.dropoff);
    if (!dropoff?.address) fail('INVALID_ADDRESS', 'Enter where the rider delivers the parcel.');
    const r = await client.models.Shipment.update({ id: s.id, dropoff } as any);
    if (r.errors?.length || !r.data) fail('UPDATE_FAILED');
    return { shipment: r.data };
  },
  async callRider(c) {
    seller(c); const s = needShipment(c);
    await getMessaging().callWithMessage(s.riderPhone, riderText(s.riderLang, 'voice', { ref: s.riderRef ?? '' }));
    return { ok: true };
  },
  /** The person collecting is not the rider on this job: the pickup is stopped and support alerted (shared/wrong-rider.ts). */
  async notMyRider(c) {
    const s = needShipment(c);
    const out = await stopPickup(client, s, c.agreement, c.sub);
    if (c.agreement.senderId) await tell(c.agreement.senderId, 'Pickup paused', 'The seller stopped this pickup to check who came for the parcel. Your money stays held. Cleer is helping them.', c.agreement);
    return out;
  },

  // ---------- BUS / PARK ----------
  async registerBus(c) {
    seller(c);
    const { busCompany, originPark, destinationPark, waybillNumber, waybillPhotoKey, packingPhotoKeys = [], packingVideoKey } = c.p;
    if (!busCompany || !destinationPark || !waybillNumber || !waybillPhotoKey) fail('MISSING_FIELDS', 'Bus company, destination park, waybill number and a waybill photo are required.');
    if (!packingPhotoKeys.length) fail('PACKING_PHOTOS_REQUIRED', 'Add at least one photo of the sealed package.');
    assertMedia([waybillPhotoKey, ...packingPhotoKeys, ...(packingVideoKey ? [packingVideoKey] : [])]);
    const busDriverPhone = optionalPhone(c.p.driverPhone, 'driver’s phone'), busAgentPhone = optionalPhone(c.p.agentPhone, 'park agent’s phone');
    const busPlate = shortText(c.p.busPlate, 16)?.toUpperCase();
    // The listed companies all have park agents: their number is what the buyer calls when the parcel is late. Any other
    // bus (a private bus or one the app doesn't list) has no agent, so the driver's number is the one the buyer calls.
    if (isListedBus(busCompany) && !busAgentPhone) fail('AGENT_PHONE_REQUIRED', 'Add the park agent’s phone, so the buyer can call them when collecting.');
    if (!isListedBus(busCompany) && !busDriverPhone) fail('DRIVER_PHONE_REQUIRED', 'Add the driver’s phone, so the buyer can call them when collecting.');
    const busCollectorName = shortText(c.p.collectorName, 80) ?? undefined;
    const etaDays = [0, 1, 2, 3].includes(Number(c.p.etaDays)) ? Number(c.p.etaDays) : 3;
    const busExpectedAt = new Date(Date.now() + Math.max(etaDays, 0) * 86_400_000 + 12 * 3_600_000).toISOString();
    const { s } = await createShipment(c, 'BUS', { busCompany, originPark, destinationPark, waybillNumber, packingVideoKey, busPlate, busDriverPhone, busAgentPhone, busCollectorName, busExpectedAt, status: 'IN_TRANSIT' });
    await appendDeliveryEvent(client, s, { type: 'PACKING_PHOTO', source: 'SELLER_APP', actorId: c.sub, mediaKeys: packingPhotoKeys, lat: c.p.lat, lng: c.p.lng });
    // Packing video is best practice, not required. When present it's the seller's strongest proof against late claims.
    if (packingVideoKey) await appendDeliveryEvent(client, s, { type: 'PACKING_VIDEO', source: 'SELLER_APP', actorId: c.sub, mediaKeys: [packingVideoKey] });
    await appendDeliveryEvent(client, s, { type: 'WAYBILL', source: 'SELLER_APP', actorId: c.sub, note: `${busCompany} · ${waybillNumber}`, mediaKeys: [waybillPhotoKey] });
    await appendDeliveryEvent(client, s, { type: 'DEPARTED', source: 'SELLER_APP', actorId: c.sub, note: `${originPark ?? ''} → ${destinationPark}` });
    await notifyBuyer(c, 'Sent by bus', `${busCompany} waybill ${waybillNumber} to ${destinationPark}${busCollectorName ? `, under the name ${busCollectorName}` : ''}. Bring an ID. The park may charge you storage if you collect late. Check the package at the park before you confirm.`);
    return { shipment: s };
  },
  async busArrived(c) {
    const s = needShipment(c);
    assertMedia(c.p.photoKeys);
    await moveShipment(client, s, 'AT_PARK');
    await appendDeliveryEvent(client, s, { type: 'AT_PARK', source: 'BUYER_APP', actorId: c.sub, lat: c.p.lat, lng: c.p.lng, mediaKeys: c.p.photoKeys });
    await tell(c.agreement.recipientId, 'Your parcel is at the bus park', 'The buyer says the parcel has reached the bus park. They will check it and confirm.', c.agreement);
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
    // A place's position is kept only when the buyer pinned it or is standing there: "my location" from home would
    // otherwise refuse both people's check-in at the real venue.
    const pinned = c.p.pinnedVenue === true;
    const point = pinned ? venuePoint(place.lat, place.lng) : null;
    if (pinned && !point) fail('INVALID_PLACE', 'That spot isn’t on the map. Search again or drop the pin.');
    const text = (v: unknown, n: number) => typeof v === 'string' && v.trim() ? v.trim().slice(0, n) : undefined;
    const venue = { name: String(place.name).slice(0, 120), address: text(place.address, 200), state: text(place.state, 40), kind: text(place.kind, 12), lat: point?.lat, lng: point?.lng };
    const extra = { meetupPlace: venue, meetupAt: at, meetupWaitMinutes: wait, meetupFlexible: c.p.flexible !== false };
    // The gate allows this only with no open delivery, or to change the buyer's own meetup before the handover.
    if (!isActive(s)) s = (await createShipment(c, 'MEETUP', { ...extra, status: 'BOOKED' })).s;
    else await client.models.Shipment.update({ id: s.id, ...extra });
    if (c.agreement.recipientId) {
      await createActivityRecord(client, c.agreement.recipientId, 'DELIVERY', 'Meetup details', `The buyer set the meetup: ${place.name}. Open the delivery screen for the time.`, c.agreement.id)
        .catch(() => logger.warn('Could not notify seller about meetup'));
    }
    await appendDeliveryEvent(client, s, { type: 'MEETUP_SET', source: isSeller(c.agreement, c.sub) ? 'SELLER_APP' : 'BUYER_APP', actorId: c.sub, note: `${place.name} · ${at}`, lat: place.lat, lng: place.lng });
    return { shipment: s };
  },
  async proposeMeetupChange(c) {
    const s = needShipment(c);
    const at = c.p.at && Number.isFinite(Date.parse(c.p.at)) && Date.parse(c.p.at) > Date.now() ? c.p.at : null;
    const place = typeof c.p.placeName === 'string' && c.p.placeName.trim() ? c.p.placeName.trim().slice(0, 120) : null;
    if (!at && !place) fail('MISSING_FIELDS', 'Suggest a new time, a new place, or both.');
    await appendDeliveryEvent(client, s, { type: 'MEETUP_PROPOSED', source: 'SELLER_APP', actorId: c.sub, note: JSON.stringify({ at, place }) });
    await tell(c.agreement.senderId, 'The seller suggested a change', `${place ? `Place: ${place}. ` : ''}${at ? `Time: ${new Date(at).toLocaleString('en-NG', { timeZone: 'Africa/Lagos', weekday: 'short', hour: 'numeric', minute: '2-digit', day: 'numeric', month: 'short' })}. ` : ''}Open the delivery to accept it or keep yours.`, c.agreement);
    return { ok: true };
  },
  async meetupNoShow(c) {
    const s = needShipment(c);
    const due = Date.parse(s.meetupAt ?? '') + Number(s.meetupWaitMinutes ?? 30) * 60_000;
    if (!(Date.now() >= due)) fail('TOO_EARLY', 'Wait until the meeting time and the waiting time have passed.');
    const fromSeller = isSeller(c.agreement, c.sub);
    await appendDeliveryEvent(client, s, { type: 'NO_SHOW', source: fromSeller ? 'SELLER_APP' : 'BUYER_APP', actorId: c.sub, lat: c.p.lat, lng: c.p.lng });
    await tell(fromSeller ? c.agreement.senderId : c.agreement.recipientId, 'They waited for you', `The ${fromSeller ? 'seller' : 'buyer'} waited at the meetup and you didn’t come. Agree a new time in the chat, or choose another way to deliver.`, c.agreement);
    return { ok: true };
  },
  async meetupLeave(c) {
    // Someone doesn't feel safe: they leave, nobody is penalised, the money stays held, and Cleer is told.
    const s = needShipment(c);
    const fromSeller = isSeller(c.agreement, c.sub);
    await moveShipment(client, s, 'CANCELLED');
    await appendDeliveryEvent(client, s, { type: 'MEETUP_LEFT', source: fromSeller ? 'SELLER_APP' : 'BUYER_APP', actorId: c.sub, note: typeof c.p.reason === 'string' ? c.p.reason.slice(0, 200) : undefined, lat: c.p.lat, lng: c.p.lng });
    await updateAgreementIf(client, { id: c.agreement.id, activeShipmentId: null, lastUpdatedBy: c.sub }, { activeShipmentId: { eq: s.id } });
    await tell(fromSeller ? c.agreement.senderId : c.agreement.recipientId, 'The meetup was called off', 'The meetup was called off. Your money stays held. Agree another way to deliver.', c.agreement);
    await client.models.ExceptionCase.create({ kind: 'OTHER', severity: 'MEDIUM', status: 'OPEN', agreementId: c.agreement.id, userId: c.sub, summary: `Meetup called off by the ${fromSeller ? 'seller' : 'buyer'} (felt unsafe)`,
      suggestedAction: 'Call the person who left to check they are safe, then help both agree another way to deliver.', createdAt: new Date().toISOString() } as any).catch(() => undefined);
    return { ok: true };
  },
  /**
   * Testing only: move the practice courier one step now (collected, on the way, out for delivery, delivered), through
   * the same path a real courier's update takes, so the alerts and the buyer's check time behave as they will live.
   */
  async practiceStep(c) {
    const s = needShipment(c);
    if (process.env.AMPLIFY_DATA_BUSINESS_ENV === 'prod') fail('NOT_ALLOWED', 'The test courier is not available here.');
    const next = nextPracticeStep(s.status);
    if (!next || !s.providerRef) fail('NOT_ALLOWED', 'This test delivery has no next step.');
    await applyCourierStatus(client, s, 'mock', { providerRef: s.providerRef, status: next!, note: 'Test step', occurredAt: new Date().toISOString() });
    const now = (await client.models.Shipment.get({ id: s.id })).data;
    if (now?.status !== next) fail('TRY_AGAIN', 'The test courier could not move on just now. Nothing has changed. Please try again.');
    return { ok: true, status: next };
  },
  async askCancelCourier(c) {
    const s = needShipment(c);
    // Once per booking: a second tap finds the same case and changes nothing (no new case, no second notice).
    const made = await client.models.ExceptionCase.create({ id: cancelCaseId(s), kind: 'DELIVERY_BOOKING', severity: 'MEDIUM', status: 'OPEN', agreementId: c.agreement.id, userId: c.sub, summary: `Seller asks to cancel ${courierName(s)} booking ${s.providerRef ?? ''}`.trim(),
      suggestedAction: 'Cancel the booking with the courier, record whether they refund it (delivery.close), then the seller can book again.', createdAt: new Date().toISOString() } as any);
    if (made.errors?.length || !made.data) {
      if ((await client.models.ExceptionCase.get({ id: cancelCaseId(s) })).data) return { ok: true, alreadyAsked: true };
      fail('TRY_AGAIN', 'We could not send your request just now. Nothing has changed. Please try again.');
    }
    await tell(c.agreement.senderId, 'The seller asked to change the courier', 'The seller asked Cleer to cancel the courier booking. Your money stays held; you’ll be told when it is booked again.', c.agreement);
    return { ok: true };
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
  // The parcel a rider couldn't deliver is back with the seller. The money stays held until Cleer settles who pays the
  // trip back and whether it goes out again; the seller can arrange a new delivery meanwhile.
  async itemReturned(c) {
    const s = needShipment(c);
    await moveShipment(client, s, 'RETURNED', { issueOpenAt: s.issueOpenAt ?? new Date().toISOString() });
    // The proof event, then the trip-back settlement when it applies, or a message to the buyer (shared/rider-return.ts).
    const tripBack = await parcelBack(client, s, c.agreement, c.sub, 'SELLER_APP', c.p.photoKeys);
    return tripBack != null ? { ok: true, tripBack } : { ok: true };
  },
  async newAddress(c) {
    const s = needShipment(c);
    if (!await withinRateLimit('rider-new-address', c.sub, 5, 3600)) fail('RATE_LIMITED', 'Too many tries. Call your rider instead.');
    const { data: me } = await client.models.User.get({ id: c.sub });
    const place = dropoffPlace(c.p.dropoff, { abroad: false, phoneFallback: me?.phoneNumber });
    const out = await giveNewAddress(client, c.agreement, s, place, c.sub, env.HANDOVER_CODE_KEY, {
      // async, so a messaging set-up error becomes a refused promise the caller catches, not a failed request.
      tell: async (to, body) => getMessaging().sendSms(to, body),
      locate: async (address) => { const r = await configuredPlaceSearch(address); return r.places[0] ? { lat: r.places[0].lat, lng: r.places[0].lng } : null; },
    });
    return { ok: true, ...out };
  },
  async changeAddress(c) {
    if (!await withinRateLimit('paid-address-change', c.sub, 5, 3600)) fail('RATE_LIMITED', 'Too many tries. Message the seller instead.');
    const { data: me } = await client.models.User.get({ id: c.sub });
    const place = dropoffPlace(c.p.dropoff, { abroad: false, phoneFallback: me?.phoneNumber });
    return { ok: true, ...await changeBeforeBooking(client, c.agreement, c.shipment, place, c.sub, env.HANDOVER_CODE_KEY) };
  },
  async notArrived(c) {
    const s = needShipment(c);
    // Every press is kept for staff; the seller is told once per ten minutes, not once per tap.
    const earlier = (await listAll<any>(nextToken => client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: s.id }, { nextToken })))
      .some(e => e.type === 'NOT_ARRIVED' && Date.now() - Date.parse(e.occurredAt ?? e.createdAt) < 10 * 60_000);
    await appendDeliveryEvent(client, s, { type: 'NOT_ARRIVED', source: 'BUYER_APP', actorId: c.sub, lat: c.p.lat, lng: c.p.lng });
    if (earlier) return { ok: true };
    const followUp: Record<string, string> = {
      RIDER: 'Call your rider to check where they are.', BUS: 'Check with the bus company or park where the parcel is.',
      OWN_WAYBILL: 'Check with your courier using the waybill number.', COURIER_PRACTICE: 'This is the practice courier.',
      COURIER_BOOKED: `${courierName(s)} has it. Cleer is following its updates; report a problem if it looks stuck.`,
    };
    await tell(c.agreement.recipientId, 'Buyer says it has not arrived', `The buyer checked and the parcel is not there yet. ${followUp[kindOf(s)] ?? ''}`.trim(), c.agreement);
    return { ok: true };
  },
  async meetupChecklist(c) {
    const s = needShipment(c);
    if (c.p.items != null && !Array.isArray(c.p.items)) fail('INVALID_REQUEST');
    assertMedia(c.p.photoKeys);
    await appendDeliveryEvent(client, s, { type: 'MEETUP_CHECKLIST', source: 'BUYER_APP', actorId: c.sub, note: (c.p.items ?? []).map((x: unknown) => String(x).slice(0, 60)).slice(0, 10).join(', '), mediaKeys: c.p.photoKeys });
    return { ok: true };
  },

  // ---------- HANDOVER ----------
  async markPickedUp(c) {
    const s = needShipment(c);
    assertMedia(c.p.photoKeys);
    await moveShipment(client, s, 'PICKED_UP');
    await appendDeliveryEvent(client, s, { type: 'PICKED_UP', source: 'SELLER_APP', actorId: c.sub, mediaKeys: c.p.photoKeys, lat: c.p.lat, lng: c.p.lng });
    await tell(c.agreement.senderId, 'Rider picked up your item', `${s.riderName ?? 'The rider'} has collected it from the seller.`, c.agreement);
    return { ok: true };
  },
  /** Seller/rider enters the buyer's code at handover → DELIVERED + auto-release timer. */
  async confirmCode(c) {
    const s = needShipment(c);
    const result = await checkHandoverCode(client, s, String(c.p.code ?? ''), env.HANDOVER_CODE_KEY);
    if (result === 'EXPIRED') fail('CODE_EXPIRED', 'The code expired. Ask the buyer to get a new code in Cleer.');
    if (result === 'LOCKED') fail('CODE_LOCKED', 'Too many wrong codes. Try again in 30 minutes.');
    if (result === 'WRONG') {
      await appendDeliveryEvent(client, s, { type: 'ISSUE', source: 'SELLER_APP', actorId: c.sub, note: 'Wrong delivery code entered' });
      fail('WRONG_CODE', 'That code is not correct.');
    }
    return markDelivered(c, s, 'SELLER_APP', c.p);
  },
  async buyerConfirm(c) {
    const s = needShipment(c);
    // "I received it" sends the money, so it asks what releaseFunds asks: no release while the account is locked,
    // and the buyer's PIN (or password, until they set one). A stolen session alone can't pay the seller.
    await refuseWhileLocked(c.sub);
    await requireReleaseApproval(client, c.sub, c.p, { pepper: pinPepper(process.env), strict: pinEnforced(process.env) });
    const now = new Date().toISOString();
    await moveShipment(client, s, 'CONFIRMED', { confirmedAt: now, ...(s.deliveredAt ? {} : { deliveredAt: now }) });
    // Where the buyer was when they confirmed (for bus parcels, proof they were at the park). Optional: web may have none.
    const at = typeof c.p.lat === 'number' && typeof c.p.lng === 'number' ? { lat: c.p.lat, lng: c.p.lng, accuracyM: c.p.accuracyM } : {};
    await appendDeliveryEvent(client, s, { type: 'BUYER_CONFIRMED', source: 'BUYER_APP', actorId: c.sub, mediaKeys: c.p.photoKeys, ...at });
    if (!(await moveAgreement(client, c.agreement, 'READY_FOR_RELEASE', { releaseEligibleAt: now }, c.sub))) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
    // The buyer's word answers some holds (holdBuyerAnswers); any other (a dispute, staff, risk, a seller's report)
    // stays until it is decided, and then both sides are told the money waits for Cleer's check.
    const reason = c.agreement.autoReleaseBlocked ? c.agreement.autoReleaseBlockReason : null;
    if (reason && holdBuyerAnswers(reason, await listAll<any>(nextToken => client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: s.id }, { nextToken })))) {
      await updateAgreementIf(client, { id: c.agreement.id, autoReleaseBlocked: false, autoReleaseBlockReason: null, lastUpdatedBy: c.sub }, { autoReleaseBlockReason: { eq: reason } });
    }
    const latest = (await client.models.Agreement.get({ id: c.agreement.id })).data as any;
    const held = !!(latest?.autoReleaseBlocked || latest?.payoutHold);
    await tell(c.agreement.recipientId, 'Buyer confirmed delivery', held
      ? 'The buyer received the item and confirmed it. Cleer is doing a quick check before your payment goes out; you’ll be told when it does.'
      : 'The buyer received the item and confirmed it. Your payment is on its way.', c.agreement);
    return { ok: true, held };
  },
  /** Either side. Blocks auto-release until an admin reviews the proof. */
  async reportIssue(c) {
    const s = needShipment(c);
    assertMedia(c.p.photoKeys);
    // A flag, not a status: the delivery keeps following the courier or rider, so a later "delivered" or "failed" still arrives.
    await client.models.Shipment.update({ id: s.id, issueOpenAt: s.issueOpenAt ?? new Date().toISOString() } as any);
    const fromSeller = isSeller(c.agreement, c.sub);
    await appendDeliveryEvent(client, s, { type: 'ISSUE', source: fromSeller ? 'SELLER_APP' : 'BUYER_APP', actorId: c.sub, note: typeof c.p.note === 'string' ? c.p.note.slice(0, 500) : undefined, mediaKeys: c.p.photoKeys });
    await holdRelease(client, c.agreement, 'DELIVERY_ISSUE', c.sub);
    await tell(fromSeller ? c.agreement.senderId : c.agreement.recipientId, 'Delivery problem reported',
      `The ${fromSeller ? 'seller' : 'buyer'} reported a problem with the delivery. The money stays held while Cleer checks it.`, c.agreement);
    return { ok: true };
  },
  /**
   * The buyer refuses the parcel at the door, with a reason (shared/door-outcome.ts). The seller's fault: the money is
   * held and the app opens a dispute (the seller can agree there, or Cleer decides with the rider's photos); nothing is
   * refunded on the buyer's word. The buyer's own choice: the deal settles at once, with the delivery fee kept out of
   * the refund (the parcel was picked up: the gate allows this only while the rider has it).
   */
  async refuseParcel(c) {
    buyer(c);
    const s = needShipment(c);
    const reason = c.p.reason;
    if (!isSellerFault(reason) && !isBuyerChoice(reason)) fail('INVALID_REQUEST', 'Choose why you are refusing the parcel.');
    if (reason === 'LATE' && !lateEnough(c.agreement.deliverBy, Date.now())) {
      fail('NOT_LATE', 'It is not yet more than 24 hours past the promised delivery time. Choose another reason, or accept the parcel.');
    }
    assertMedia(c.p.photoKeys);
    const now = new Date().toISOString(), a = c.agreement;
    const note = `Refused at the door: ${REFUSAL_LABELS[reason as RefusalReason]}`;
    let next: 'DISPUTE' | 'REFUND' | 'SETTLE';
    if (isSellerFault(reason)) {
      // Held first, so nothing can pay out while the dispute is opened.
      await holdRelease(client, a, `REFUSED:${reason}`, c.sub);
      next = 'DISPUTE';
    } else {
      // The seller carried it themselves (their own rider's fee was paid with the item): that fee is theirs, the item
      // price comes back, settled as a split release. Otherwise an ordinary cancellation: courier money already spent
      // stays out of the refund (shared/rules.ts refundBreakdown), the rest comes back.
      const sellerShipping = a.deliveryFeeState === 'SELLER_SHIPS' && a.activeShipmentId ? deliveryFeeOf(a) : 0;
      if (sellerShipping > 0) {
        const releaseEligibleAt = new Date(Date.now() + RULES.release.coolOffMs).toISOString();
        if (!(await moveAgreement(client, a, 'PROCESSING_RELEASE', { statusReason: refusedStatusReason(reason), releaseEligibleAt }, c.sub))) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
        next = 'SETTLE';
      } else {
        await finalizeCancel(client, a, 'BUYER_REFUSED', c.sub);
        next = 'REFUND';
      }
    }
    // The decision is written; the rider is now taking it back. A failure from here on never undoes it.
    await moveShipment(client, s, 'RETURNING', { issueOpenAt: s.issueOpenAt ?? now }).catch(() => logger.warn('refused parcel: shipment not moved', { shipmentId: s.id }));
    await appendDeliveryEvent(client, s, { type: 'ISSUE', source: 'BUYER_APP', actorId: c.sub, note, mediaKeys: c.p.photoKeys }).catch(() => undefined);
    if (s.riderPhone) await bestEffortSms(s.riderPhone, `Cleer delivery ${s.riderRef ?? ''}: the buyer refused the parcel. Take it back to the seller.`.replace('  ', ' '));
    await tell(a.recipientId, 'Buyer refused the parcel', next === 'DISPUTE'
      ? `${note}. The rider is bringing it back. The money stays held: answer the buyer’s case with your side and any proof.`
      : `${note}. The rider is bringing it back. ${next === 'SETTLE' ? 'Your delivery fee is paid to you; the item price goes back to the buyer.' : 'The buyer is refunded, less the delivery already paid for.'}`, a);
    return { ok: true, next, reason };
  },
  async cancel(c) {
    // The gate has already checked the kind, the stage (before the parcel leaves) and who may cancel.
    const s = needShipment(c);
    const kind = kindOf(s);
    // Works whether a rider's fee is unpaid, already expired, or paid (refunded to the payer).
    if (s.riderFeeAgreementId) await endRiderFee(client, s, c.sub);
    if (kind === 'COURIER_BOOKED' || kind === 'COURIER_PRACTICE') {
      // Who paid for this courier is read before anything is cancelled. If that record cannot be read, nothing is undone
      // on a guess: the seller is asked to try again while the booking still stands.
      const owed: any = await client.models.FeeRecovery.get({ id: `DLV-${s.id}` });
      if (owed.errors?.length) {
        logger.error('delivery cost record unreadable, courier not cancelled', { agreementId: c.agreement.id, shipmentId: s.id, errors: owed.errors });
        fail('TRY_AGAIN', 'We could not cancel this delivery just now. Nothing has changed. Please try again.');
      }
      // The courier must confirm the cancellation. If it refuses or does not answer, the booking stands and Cleer keeps
      // following the parcel: marking it cancelled here would stop tracking a parcel that may still move.
      try { await courierByName(s.provider).cancel(s.providerRef); }
      catch (e) {
        logger.warn('courier cancel not confirmed', { agreementId: c.agreement.id, shipmentId: s.id, e: String((e as Error)?.message ?? e).slice(0, 200) });
        fail('COURIER_CANCEL_REFUSED', `${courierName(s)} did not confirm the cancellation, so the booking still stands and Cleer keeps following it. Try again shortly, or report a problem if the parcel should not move.`);
      }
      // Confirmed before collection, so the courier's cost is given back: every payment that paid for this booking is
      // unused again (the buyer's fee, their extra, the seller's payment), ready for the next booking or to go back.
      // A booking from before payments were recorded with it may have a seller debt instead: that is waived.
      const used = paymentsUsedBy(s, owed.data);
      if (used.held && c.agreement.deliveryFeeState === 'BOOKED') await client.models.Agreement.update({ id: c.agreement.id, deliveryFeeState: 'QUOTED', deliveryBookedPrice: null } as any);
      if (owed.data?.status === 'OPEN') await client.models.FeeRecovery.update({ id: owed.data.id, status: 'WAIVED' } as any);
      if (used.seller && c.agreement.deliverySellerPaymentUsed) {
        await unspendSellerPayment(client, c.agreement);
        await client.models.Agreement.update({ id: c.agreement.id, deliverySellerPaymentUsed: false } as any);
      }
      if (used.topUp && !await releaseTopUp(client, c.agreement)) {
        logger.error('delivery top-up still marked used after its courier was cancelled', { agreementId: c.agreement.id, shipmentId: s.id });
        await holdRelease(client, c.agreement, 'DELIVERY_TOPUP_REVIEW', c.sub).catch(() => undefined);
      }
    }
    await moveShipment(client, s, 'CANCELLED');
    const byBuyer = c.role === 'BUYER';
    await appendDeliveryEvent(client, s, { type: 'CANCELLED', source: byBuyer ? 'BUYER_APP' : 'SELLER_APP', actorId: c.sub, note: typeof c.p.reason === 'string' ? c.p.reason.slice(0, 200) : undefined });
    await updateAgreementIf(client, { id: c.agreement.id, activeShipmentId: null, lastUpdatedBy: c.sub }, { activeShipmentId: { eq: s.id } });
    const what: Record<string, string> = { RIDER: 'rider', BUS: 'bus delivery', MEETUP: 'meetup', COURIER_BOOKED: 'courier booking', COURIER_PRACTICE: 'practice courier booking' };
    await tell(byBuyer ? c.agreement.recipientId : c.agreement.senderId, 'Delivery cancelled',
      `The ${byBuyer ? 'buyer' : 'seller'} cancelled the ${what[kind] ?? 'delivery'}. The money stays held until another way to deliver is set up.`, c.agreement);
    if (kind === 'RIDER' && s.riderPhone) await bestEffortSms(s.riderPhone, `Cleer delivery ${s.riderRef ?? ''} was cancelled. Do not collect or deliver this item.`.replace('  ', ' '));
    return { ok: true };
  },
  async resendCode(c) {
    const s = needShipment(c);
    // The same code every time until it expires, so the one on screen, in a text or written down all still work. Only
    // an expired code (or one from before codes were kept to show again) is replaced by a new one.
    let current = await currentHandoverCode(client, s, env.HANDOVER_CODE_KEY);
    if (!current) {
      const code = sixDigitCode(), expiresAt = handoverExpiry();
      await setHandoverCode(client, s.id, code, env.HANDOVER_CODE_KEY, expiresAt);
      await client.models.Shipment.update({ id: s.id, handoverCodeHash: null, handoverCodeExpiresAt: expiresAt });
      current = { code, expiresAt };
    }
    // "Text me my code": for a buyer with poor data at the handover, the same code by SMS.
    let texted = false;
    if (c.p.sms === true) {
      const { data: b } = await client.models.User.get({ id: c.agreement.senderId });
      if (b?.phoneNumber && b.isPhoneVerified !== false) texted = await bestEffortSms(b.phoneNumber, `Cleer: your delivery code for "${shortDesc(c.agreement)}" is ${current.code}. Give it only after you have checked the item.`);
    }
    return { handoverCode: current.code, expiresAt: current.expiresAt, ...(c.p.sms === true ? { texted } : {}) }; // shown only to the buyer
  },
};

export async function markDelivered(c: { sub: string; agreement: any }, s: any, source: string, p: any = {}) {
  const now = new Date().toISOString();
  await moveShipment(client, s, 'DELIVERED', { deliveredAt: now });
  await appendDeliveryEvent(client, s, { type: 'CODE_CONFIRMED', source, actorId: c.sub, lat: p.lat, lng: p.lng, mediaKeys: p.photoKeys });
  // v6: window comes from shared rules (meetup = instant release, perishable 2h, Gold 12h, else 24h).
  await startInspection(client, c.agreement, c.sub, { deliveryMethod: s.method, codeUsed: usesHandoverCode(kindOf(s)) });
  return { ok: true };
}

/** The event that proves delivery for this kind: the code typed at the handover, or the courier's own delivered record. */
const deliveryProven = (kind: Kind, e: any) => proofOf(kind) === 'COURIER_RECORD' ? e.type === 'DELIVERED' && e.source === 'COURIER_API' : e.type === 'CODE_CONFIRMED';

function canExtendInspection(c: Ctx, events: any[]) {
  const a = c.agreement;
  return isBuyer(a, c.sub) && a.category === 'physical_goods' && a.disbursementType === 'ONE_TIME' &&
    a.status === 'READY_FOR_RELEASE' && !a.isPerishable && !a.inspectionExtendedAt &&
    !a.autoReleaseBlocked && !a.payoutHold && Date.parse(a.releaseEligibleAt) > Date.now() &&
    c.shipment?.status === 'DELIVERED' && events.some(e => deliveryProven(kindOf(c.shipment), e));
}

async function addSellerTracking(c: Ctx, domestic: boolean) {
  seller(c);
  if (c.agreement.category !== 'physical_goods' || c.agreement.disbursementType !== 'ONE_TIME' ||
      !['FUNDED', 'IN_PROGRESS'].includes(c.agreement.status) || c.agreement.payoutHold || c.agreement.autoReleaseBlocked) {
    fail('TRACKING_UNAVAILABLE', 'Add tracking to a paid product order before it is marked delivered.');
  }
  if (c.shipment?.status === 'CONFIRMED') fail('TRACKING_UNAVAILABLE', 'The buyer already confirmed this delivery.');
  const tracking = domestic ? domesticTracking(c.p) : internationalTracking(c.p);
  // A parcel the buyer paid to send abroad goes to the country they gave.
  const to = openAddress(env.HANDOVER_CODE_KEY, c.agreement.deliveryDropoff);
  if (!domestic && to?.country && to.country !== tracking.destinationCountry) fail('INVALID_DESTINATION', `This parcel is going to ${to.country}. Check the country on the tracking.`);
  assertMedia(c.p.waybillPhotoKey ? [String(c.p.waybillPhotoKey)] : []);
  const { s } = await createShipment(c, 'COURIER', { ...tracking, status: 'IN_TRANSIT' });
  // The buyer paid Cleer for a courier, and the seller sent it with their own instead: that delivery fee is the
  // seller's now (paid with their payout, as for any parcel the seller ships). Until tracking existed it was the buyer's.
  const buyerFee = c.agreement.deliveryFeeState === 'QUOTED' ? deliveryFeeOf(c.agreement) : 0;
  if (buyerFee > 0 && await updateAgreementIf(client, { id: c.agreement.id, deliveryFeeState: 'SELLER_SHIPS', lastUpdatedBy: c.sub }, { deliveryFeeState: { eq: 'QUOTED' } }))
    await tell(c.sub, 'Delivery fee is yours', `You sent it with your own courier, so the buyer’s ${naira(buyerFee)} delivery fee is paid to you with the item price once the buyer has it.`, c.agreement);
  await appendDeliveryEvent(client, s, {
    type: 'BOOKED', source: 'SELLER_APP', actorId: c.sub,
    note: `Seller added ${tracking.provider} tracking ${tracking.waybillNumber} · ${tracking.destinationCountry}`,
    mediaKeys: c.p.waybillPhotoKey ? [c.p.waybillPhotoKey] : [],
  });
  await recordPacking(c, s);
  if (domestic) {
    await notifyBuyer(c, 'Courier waybill added', 'The seller added a courier tracking number. Open the delivery screen for details. Confirm only after you receive and check your parcel.');
  } else {
    const photos = Array.isArray(c.p.packingPhotoKeys) ? c.p.packingPhotoKeys.length : 0;
    const me = photos > 0 ? (await client.models.User.get({ id: c.sub })).data : null;
    const say = abroadShippedAlert({ sellerFirstName: me?.firstName, carrier: tracking.provider, photos });
    await notifyBuyer(c, say.heading, say.body);
    await inviteAbroadRecipient(c, s);
  }
  return { shipment: s };
}

/**
 * A parcel sent abroad to someone other than the buyer: that person gets their own link (by WhatsApp, text and email,
 * whichever reach them) to follow the parcel, say it arrived, or report a problem with photos. The link never shows the
 * price or the seller, and never releases money: the buyer is told and releases. Sent once, when the parcel ships.
 */
async function inviteAbroadRecipient(c: Ctx, shipment: any) {
  try {
    const to = openAddress(env.HANDOVER_CODE_KEY, c.agreement.deliveryDropoff);
    if (!to?.country || to.country === 'NG' || !to.phone) return;
    // Never guess the site: a link to the wrong one (say production from testing) would be worse than none.
    const base = process.env.PUBLIC_WEB_BASE;
    if (!base) { logger.warn('abroad receiver link skipped: PUBLIC_WEB_BASE not set'); return; }
    const { data: buyerUser } = await client.models.User.get({ id: c.agreement.senderId });
    // The buyer is the receiver: they follow it in their own app.
    if (buyerUser?.phoneNumber && buyerUser.phoneNumber === to.phone) return;
    const existing = (await client.models.TrustedPerson.trustedPeopleByAgreement({ agreementId: c.agreement.id })).data ?? [];
    if (existing.some((t: any) => t.role === 'ABROAD_RECIPIENT' && t.status !== 'REVOKED')) return;
    const token = randomBytes(18).toString('base64url');
    const created = await client.models.TrustedPerson.create({
      ownerId: c.agreement.senderId, agreementId: c.agreement.id, name: to.name, phoneE164: to.phone, relationship: 'OTHER', role: 'ABROAD_RECIPIENT',
      ...(to.email ? { email: to.email } : {}), canReport: true, canRelease: false, tokenHash: sha256(token),
      linkExpiresAt: new Date(Date.now() + 60 * 86_400_000).toISOString(), status: 'INVITED', checks: [], participants: [c.agreement.senderId],
    } as any);
    if (created.errors?.length || !created.data) { logger.warn('abroad receiver link not created'); return; }
    await client.models.Agreement.update({ id: c.agreement.id, trustedPersonId: created.data.id } as any);
    const link = `${base}/t/${token}`;
    const first = String(to.name).split(' ')[0];
    const text = `${first}, a parcel is on its way to you from Nigeria (${shipment.provider ?? 'courier'} ${shipment.waybillNumber ?? ''}). Follow it and tell us when it arrives: ${link}. Import duty, if any, is paid on arrival.`;
    const sent = await bestEffortRiderWhatsApp(to.phone, to.name, '', text);
    if (!sent) { try { await getMessaging().sendSms(to.phone, `Cleer: ${text}`); } catch { logger.warn('abroad receiver SMS not sent'); } }
    if (to.email && process.env.NOTIFICATION_FROM_EMAIL) {
      const { SESv2Client, SendEmailCommand } = await import('@aws-sdk/client-sesv2');
      await new SESv2Client({}).send(new SendEmailCommand({ FromEmailAddress: process.env.NOTIFICATION_FROM_EMAIL, Destination: { ToAddresses: [to.email] },
        Content: { Simple: { Subject: { Data: 'Your parcel from Nigeria is on its way' }, Body: { Text: { Data: text } } } } })).catch(() => logger.warn('abroad receiver email not sent'));
    }
    await notifyBuyer(c, `We sent ${first} a link`, `${first} can follow the parcel, say it arrived, or report a problem: ${link}. You still release the money.`);
  } catch (e) { logger.warn('abroad receiver invite failed', { reason: String((e as Error)?.message ?? e).slice(0, 200) }); }
}

async function notifyBuyer(c: Ctx, heading: string, text: string) {
  if (c.agreement.senderId) await createActivityRecord(client, c.agreement.senderId, 'DELIVERY', heading, text, c.agreement.id, undefined, c.agreement.description);
}

// The seller's pickup code is made when the rider's link is first opened, so only a rider who was sent the link is told to give one.

/** Keeps the riders a seller used, newest first (at most 5), so the next job is one tap. Never fails the assignment. */
async function rememberRider(sellerId: string, r: { name?: unknown; phone: string; phoneType: string; lang: string }) {
  try {
    const { data: me } = await client.models.User.get({ id: sellerId });
    let list: any[] = [];
    try { const raw = (me as any)?.savedRiders; list = Array.isArray(raw) ? raw : JSON.parse(raw ?? '[]'); } catch { list = []; }
    const entry = { name: String(r.name ?? '').trim().slice(0, 60), phone: r.phone, phoneType: r.phoneType, lang: r.lang };
    const next = [entry, ...list.filter((x: any) => x?.phone !== r.phone)].slice(0, 5);
    await client.models.User.update({ id: sellerId, savedRiders: JSON.stringify(next) } as any);
  } catch { /* a missed save only means typing the rider again next time */ }
}
async function bestEffortSms(phone: string, message: string) {
  try { await getMessaging().sendSms(phone,message); return true; }
  catch { logger.warn('Delivery SMS unavailable; in-app code/manual rider link retained'); return false; }
}
const issueRiderLink = (s: any) => issueSharedRiderLink(client, s);

/** A drop-off typed for a rider, cut down to what a shipment stores (name, address, state, position). Anything else is dropped. */
function riderDropoff(p: any) {
  if (!p || typeof p !== 'object') return undefined;
  const str = (v: any, max: number) => typeof v === 'string' && v.trim() ? v.trim().slice(0, max) : undefined;
  const num = (v: any, lim: number) => typeof v === 'number' && Number.isFinite(v) && Math.abs(v) <= lim ? v : undefined;
  // A landmark is how most Nigerian addresses are found, so it travels with the address (a stored place has no field for it).
  const address = str([str(p.address, 300), str(p.landmark, 120)].filter(Boolean).join(' · '), 300), name = str(p.name, 200) ?? address;
  if (!name) return undefined;
  return Object.fromEntries(Object.entries({ name, address, state: str(p.state, 40), lat: num(p.lat, 90), lng: num(p.lng, 180) }).filter(([, v]) => v !== undefined));
}

/**
 * Where a rider collects: what the seller typed, else the deal's own pickup (a shop's address or the courier pickup
 * given for this deal), else the seller's saved pickup when the seller sends the rider. Undefined when none is known: the rider page then asks the
 * rider to call the seller.
 */
/** A pickup address short enough for one SMS: the first 60 characters, cut at a word. */
function shortPlace(v: unknown) {
  const t = typeof v === 'string' ? v.replace(/\s+/g, ' ').trim() : '';
  if (!t) return undefined;
  return t.length <= 60 ? t : `${t.slice(0, 60).replace(/[\s,]+\S*$/, '')}…`;
}
async function riderPickup(c: any) {
  const typed = riderDropoff(c.p.pickup);
  if (typed) return typed;
  const known = await pickupForAgreement(c.agreement).catch(() => null);
  if (known) return riderDropoff(known);
  // The seller's own saved address only when the seller is the one sending the rider: it is private to them otherwise.
  if (!isSeller(c.agreement, c.sub)) return undefined;
  return riderDropoff(storedPlace(((await client.models.User.get({ id: c.sub })).data as any)?.courierPickup));
}

/** The same courier service asked again for an expired booking price. Never books at a higher price than was signed. */
async function requoteSame(q: BoundQuote, dropoff: any, cp: any, itemValue: number) {
  const again = 'These prices have expired. Get prices again.';
  let fresh: any[] = [];
  try { fresh = await cp.quote(q.pickup, dropoff, q.w!, q.v ?? itemValue, q.dm); } catch { fail('QUOTE_EXPIRED', again); }
  const same = fresh.filter(x => x.serviceName === q.svc && Number.isFinite(x.price) && x.price > 0).sort((a, b) => a.price - b.price)[0];
  if (!same) fail('QUOTE_EXPIRED', 'This courier option is no longer offered. Get prices again.');
  if (toKobo(same.price) > toKobo(q.price)) fail('PRICE_WENT_UP', `The courier’s price went up from ${naira(q.price)} to ${naira(same.price)}. Get prices again: you only pay the difference.`);
  return { quoteId: same.quoteId as string, price: same.price as number };
}

// ---------- courier prices before payment ----------

type QuoteContext = { kind: PreQuote['k']; valueBound?: boolean; id: string; quantity: number; sellerId: string; valueNgn: number; pickup: any; weightKg: number; dims?: { length: number; width: number; height: number }; perishable: boolean };
const NOT_SET_UP = 'This seller has not set up courier delivery. Choose another way to receive it.';

/**
 * The courier price on the deal with the buyer's full address. The address lives in deliveryDropoff (buyer-only);
 * deals priced before that field existed kept it inside the quote.
 */
function paidQuoteOf(agreement: any): (PreQuote & { dropoff: any }) | null {
  const raw = agreement.deliveryQuote;
  if (!raw) return null;
  try {
    const q = typeof raw === 'string' ? JSON.parse(raw) : raw;
    const dropoff = openAddress(env.HANDOVER_CODE_KEY, agreement.deliveryDropoff) ?? (q?.dropoff ? storedPlace(q.dropoff) : null);
    return dropoff && q?.provider ? { ...q, dropoff } : null;
  } catch { return null; }
}

async function listingParcel(listingId: string, quantity: number) {
  const { data: l } = await client.models.Listing.get({ id: listingId });
  if (!l || !l.active) fail('UNAVAILABLE');
  if (!(l!.deliveryMethods ?? ['COURIER']).includes('COURIER') || l!.category !== 'physical_goods' || l!.bookingStartsAt) fail('COURIER_NOT_OFFERED', NOT_SET_UP);
  const { data: store } = await client.models.Storefront.get({ id: l!.storefrontId });
  const pickup = pickupOf(store);
  const unit = Number((l as any).weightKg);
  if (!store || !pickup || !(unit > 0)) fail('COURIER_NOT_SET_UP', NOT_SET_UP);
  const weightKg = Math.round(unit * quantity * 100) / 100;
  if (weightKg > 50) fail('TOO_HEAVY', 'This order is too heavy for a courier. Reduce the quantity or choose another way to receive it.');
  const [length, width, height] = [(l as any).lengthCm, (l as any).widthCm, (l as any).heightCm];
  return { listing: l!, pickup: pickup!, weightKg, dims: length && width && height ? { length, width, height } : undefined };
}

const pickupOf = (store: any) => storedPlace(store?.pickupPlace);

/** Where the courier collects from: the shop's saved address for a shop order, otherwise what the seller gave for this deal. */
async function pickupForAgreement(agreement: any) {
  if (!agreement.storefrontListingId) return pickupOf({ pickupPlace: agreement.deliveryPickup });
  const { data: l } = await client.models.Listing.get({ id: agreement.storefrontListingId });
  if (!l || l.ownerId !== agreement.recipientId) return null;
  return pickupOf((await client.models.Storefront.get({ id: l.storefrontId })).data);
}

/** What is being sent on a deal that did not come from a shop listing. */
function dealParcel(agreement: any): { weightKg: number; dims?: { length: number; width: number; height: number } } | null {
  try {
    const raw = typeof agreement.deliveryParcel === 'string' ? JSON.parse(agreement.deliveryParcel) : agreement.deliveryParcel;
    return raw && raw.weightKg > 0 ? { weightKg: raw.weightKg, dims: raw.dims ?? undefined } : null;
  } catch { return null; }
}

const isGoods = (a: any) => String(a.category ?? '').toLowerCase() === 'physical_goods';
const sellerOfDeal = (a: any) => (a.initiatorRole === 'RECIPIENT' ? a.initiatorId : a.recipientId) as string | null | undefined;

/** A deal the seller made and sent to this person, who has not accepted yet: they may see a courier price first. */
async function invitedDeal(sub: string, shortCode: string) {
  const { data: rows } = await client.models.Agreement.listAgreementByShortCode({ shortCode });
  const a = rows?.[0];
  const gone = () => fail('NOT_FOUND', 'This link is no longer available.');
  // A deal a seller makes is published already waiting for payment; it is still an open invite until a buyer joins.
  const open = !!a && ['AWAITING_RECIPIENT', 'AWAITING_FUNDING'].includes(a.status ?? '') && (a.participants ?? []).every((id: string | null) => id === a.initiatorId);
  if (!a || !open || a.initiatorRole !== 'RECIPIENT' || a.initiatorId === sub || a.linkRevokedAt) return gone();
  if (a.linkExpiresAt && new Date(a.linkExpiresAt) < new Date()) return gone();
  if (a.linkLocked && a.invitedPhone) {
    const { data: me } = await client.models.User.get({ id: sub });
    if (!me?.phoneNumber || me.phoneNumber !== a.invitedPhone) return gone();
  }
  return a;
}

/** What is being delivered, from where, and who may ask. Nothing here comes from the caller except which thing. */
async function quoteContext(sub: string, agreementId: string, p: any): Promise<QuoteContext> {
  if (p.listingId) {
    const quantity = p.quantity == null ? 1 : Number(p.quantity);
    if (!Number.isInteger(quantity) || quantity < 1 || quantity > 100) fail('INVALID_QUANTITY');
    const { listing, pickup, weightKg, dims } = await listingParcel(String(p.listingId), quantity);
    if (listing.ownerId === sub) fail('OWN_LISTING');
    return { kind: 'listing', id: listing.id, quantity, sellerId: listing.ownerId, valueNgn: Math.round(listing.price * quantity * 100) / 100, pickup, weightKg, dims, perishable: !!(listing as any).isPerishable };
  }
  if (p.linkId) {
    // A payment link with courier delivery: priced before the deal is made, from the link's pickup and weight.
    const { data: l } = await client.models.PaymentLink.get({ id: String(p.linkId) });
    const link: any = l;
    if (!link || !link.active) fail('UNAVAILABLE', 'This link is no longer active.');
    if (link.ownerId === sub) fail('OWN_LINK', 'You can’t pay your own link.');
    const pickup = storedPlace(link.pickupPlace);
    if (!link.deliveryEnabled || link.amount == null || link.monthlyRetainer || !pickup || !(link.weightKg > 0)) fail('COURIER_NOT_SET_UP', NOT_SET_UP);
    return { kind: 'paymentLink', id: link.id, quantity: 1, sellerId: link.ownerId, valueNgn: link.amount, pickup: pickup!, weightKg: link.weightKg, perishable: false };
  }
  if (p.recipientPhone) {
    // Send funds, before the deal exists: the person being paid has saved where couriers collect from, and the buyer
    // says how big the parcel is. The seller confirms the parcel when they accept.
    const phone = String(p.recipientPhone), value = Number(p.itemNgn), parcel = cleanParcel(p);
    if (!/^\+\d{10,15}$/.test(phone) || !(value >= 100)) fail('INVALID_REQUEST');
    const { data: matches } = await client.models.User.userByPhone({ phoneNumber: phone });
    const sellers = (matches ?? []).filter((u: any) => u.isPhoneVerified === true && u.id !== sub && !['FROZEN', 'CLOSED'].includes(u.accountStatus) && storedPlace(u.courierPickup));
    // One clear answer whether the number is unknown, unverified or has no address saved: nothing about the person leaks.
    if (sellers.length !== 1) fail('COURIER_AFTER_ACCEPT', 'You’ll see the courier price once the seller accepts and says where it is collected from.');
    const seller: any = sellers[0];
    return { kind: 'recipient', valueBound: true, id: seller.id, quantity: 1, sellerId: seller.id, valueNgn: Math.round(value * 100) / 100, pickup: storedPlace(seller.courierPickup)!, weightKg: parcel.weightKg, dims: parcel.dims, perishable: false };
  }
  // Either a deal the caller is already the buyer on, or one a seller sent them that they have not accepted yet.
  const a: any = p.shortCode ? await invitedDeal(sub, String(p.shortCode)) : (await client.models.Agreement.get({ id: agreementId })).data;
  if (!a || (!p.shortCode && !isBuyer(a, sub))) fail('NOT_FOUND');
  if (!p.shortCode && a.status !== 'AWAITING_FUNDING') fail('TOO_LATE', 'Delivery can only be chosen before you pay.');
  if (a.disbursementType !== 'ONE_TIME' || a.currency !== 'NGN' || a.serviceKind) fail('COURIER_NOT_OFFERED', NOT_SET_UP);
  const sellerId = sellerOfDeal(a);
  if (!sellerId) fail('COURIER_NOT_SET_UP', NOT_SET_UP);
  if (a.storefrontListingId) {
    const quantity = a.storefrontQuantity ?? 1;
    const { pickup, weightKg, dims } = await listingParcel(a.storefrontListingId, quantity);
    return { kind: 'agreement', id: a.id, quantity, sellerId: sellerId!, valueNgn: itemAmountOf(a), pickup, weightKg, dims, perishable: !!a.isPerishable };
  }
  const pickup = pickupOf({ pickupPlace: a.deliveryPickup }), parcel = dealParcel(a);
  if (!isGoods(a) || !pickup || !parcel) fail('COURIER_NOT_SET_UP', NOT_SET_UP);
  return { kind: 'agreement', id: a.id, quantity: 1, sellerId: sellerId!, valueNgn: itemAmountOf(a), pickup, weightKg: parcel!.weightKg, dims: parcel!.dims, perishable: !!a.isPerishable };
}

/** The courier needs a street, a state and a phone that reaches the buyer. No price is given on a guessed address. */
/** The buyer's own delivery address before paying: the same check couriers need at booking. */
function buyerDropoff(raw: any) {
  return courierPlace(raw, { role: 'DROPOFF' });
}

async function prequote(sub: string, agreementId: string, p: any) {
  if (!await withinRateLimit('delivery-prequote', sub, 30, 3600)) fail('RATE_LIMITED', 'Too many price checks. Try again in a little while.');
  const ctx = await quoteContext(sub, agreementId, p);
  const dropoff = buyerDropoff(p.dropoff);
  const couriers = await availableCouriers();
  const results = await Promise.allSettled(couriers.map(cp => cp.quote(ctx.pickup, dropoff, ctx.weightKg, ctx.valueNgn, ctx.dims)));
  logCourierFailures(couriers, results);
  const routed = routeQuotes({
    quotes: results.flatMap(r => r.status === 'fulfilled' ? r.value : []).filter(q => Number.isFinite(q.price) && q.price > 0),
    capabilities: name => couriers.find(cp => cp.name === name)?.capabilities,
    valueNgn: ctx.valueNgn, deliveryClass: deliveryClassOf({ isPerishable: ctx.perishable }), sort: parseSort(p.sort), unknownCapNgn: unknownCapFrom(),
    optionalCover: p.withCover === true, markupNgn: deliveryMarkupFrom(),
  });
  const ph = pickupHash(env.HANDOVER_CODE_KEY, ctx.pickup);
  // Only what the buyer needs: the courier, how long, and the full price they will pay. Never the seller's address.
  const quotes = routed.quotes.map(q => ({
    provider: q.provider, ...label(q), etaHours: q.etaHours ?? null, price: q.totalNgn, coverNgn: q.coverNgn, coverRequired: (q as any).coverRequired ?? false, tags: (q as any).tags ?? [],
    quoteToken: signPrequote(env.HANDOVER_CODE_KEY, { k: ctx.kind, id: ctx.id, n: ctx.quantity, b: sub, s: ctx.sellerId, provider: q.provider, service: q.serviceName,
      price: q.price, cover: q.coverNgn ?? 0, markup: q.markupNgn ?? 0, eta: q.etaHours, weightKg: ctx.weightKg, dims: ctx.dims, dropoff, ph, ...(ctx.valueBound ? { val: ctx.valueNgn } : {}) }, q.expiresAt),
  }));
  if (routed.quotes.length) await recordDeliveryPrice(ctx.pickup.state, dropoff.state, Math.min(...routed.quotes.map(q => q.totalNgn)));
  // The two areas (states only, never addresses) for the buyer's "Delivery (Ikeja → Lekki)" line.
  return { quotes, itemNgn: ctx.valueNgn, fromArea: ctx.pickup?.state ?? null, toArea: dropoff.state ?? null, unavailable: results.filter(r => r.status === 'rejected').length, hidden: routed.hidden };
}

/**
 * Business tools → Delivery prices: a seller checks what couriers charge from their pickup to any address, before
 * there is an order. Nothing is saved or booked and no price token is given, so these figures can't be committed to
 * a deal; the real price is worked out again on the order. The buyer's phone isn't known yet, so the seller's own
 * number stands in for the courier check.
 */
async function priceCheck(sub: string, p: any) {
  if (!await withinRateLimit('delivery-pricecheck', sub, 30, 3600)) fail('RATE_LIMITED', 'Too many price checks. Try again in a little while.');
  const me: any = (await client.models.User.get({ id: sub })).data;
  const saved = storedPlace(me?.courierPickup);
  const pickup = p.pickup ? courierPlace(p.pickup, { role: 'PICKUP', phoneFallback: me?.phoneNumber }) : saved;
  if (!pickup) fail('NO_SAVED_PICKUP', 'Add the address couriers collect from first.');
  // Only a price: no buyer is involved yet, so the pickup phone stands in for the buyer's (a seller abroad has no Nigerian number of their own).
  const dropoff = courierPlace(p.dropoff, { role: 'DROPOFF', phoneFallback: pickup!.phone ?? me?.phoneNumber });
  const parcel = cleanParcel(p);
  const valueNgn = Math.round(Number(p.itemNgn) * 100) / 100;
  if (!(valueNgn >= 100 && valueNgn <= 50_000_000)) fail('INVALID_REQUEST', 'Enter what the item is worth, from ₦100.');
  const couriers = await availableCouriers();
  const results = await Promise.allSettled(couriers.map(cp => cp.quote(pickup!, dropoff, parcel.weightKg, valueNgn, parcel.dims)));
  logCourierFailures(couriers, results);
  const routed = routeQuotes({
    quotes: results.flatMap(r => r.status === 'fulfilled' ? r.value : []).filter(q => Number.isFinite(q.price) && q.price > 0),
    capabilities: name => couriers.find(cp => cp.name === name)?.capabilities,
    valueNgn, deliveryClass: deliveryClassOf({ isPerishable: p.perishable === true }), sort: parseSort(p.sort), unknownCapNgn: unknownCapFrom(),
    optionalCover: false, markupNgn: deliveryMarkupFrom(),
  });
  if (routed.quotes.length) await recordDeliveryPrice(pickup!.state, dropoff.state, Math.min(...routed.quotes.map(q => q.totalNgn)));
  return {
    from: { address: pickup!.address, state: pickup!.state }, to: { state: dropoff.state },
    quotes: routed.quotes.map(q => ({ provider: q.provider, ...label(q), etaHours: q.etaHours ?? null, price: q.totalNgn, coverNgn: q.coverNgn ?? 0, tags: (q as any).tags ?? [] })),
    unavailable: results.filter(r => r.status === 'rejected').length, hidden: routed.hidden,
  };
}

/** How many times a buyer may decline a delivery price the seller set on one deal. */
const DECLINE_LIMIT = 2;
/** The buyer picks one price before paying. From here the deal's amount includes it and the price cannot change on them. */
async function selectQuote(sub: string, agreementId: string, p: any) {
  const { data: a } = await client.models.Agreement.get({ id: agreementId });
  if (!a || !isBuyer(a, sub)) fail('NOT_FOUND');
  const agreement = a!;
  if (agreement.status !== 'AWAITING_FUNDING') fail('TOO_LATE', 'Delivery can only be chosen before you pay.');
  if (agreement.disbursementType !== 'ONE_TIME' || agreement.currency !== 'NGN') fail('COURIER_NOT_OFFERED', NOT_SET_UP);
  // Once a payment has started, the amount it was started for must not move under it.
  const txs = await listAll<any>((nextToken) => client.models.Transaction.transactionsByAgreement({ agreementId: agreement.id }, { nextToken }));
  if (txs.some(t => t.status === 'PENDING' || t.status === 'SUCCESSFUL')) fail('PAYMENT_STARTED', 'A payment has already started for this deal, so delivery cannot be changed.');
  const item = itemAmountOf(agreement as any);
  if (p.clear === true) {
    // A delivery price the buyer picked and the seller accepted is the deal both agreed to: the buyer can't take it out
    // alone. A price the seller set (while accepting, or changed afterwards) is the buyer's to decline before paying.
    if (agreement.acceptedAt && toKobo(agreement.deliveryFee ?? 0) > 0 && !buyerMayDeclineDelivery(agreement)) {
      fail('SELLER_ACCEPTED_DELIVERY', 'The seller already accepted this deal with the courier you chose, so it can’t be removed now. You can cancel the deal before paying instead.');
    }
    // Declining sends the choice back to the seller. Twice is enough to find a price; after that the buyer cancels (free).
    const declining = !!agreement.acceptedAt && toKobo(agreement.deliveryFee ?? 0) > 0;
    if (declining && !await withinRateLimit(`delivery-decline:${agreement.id}`, sub, DECLINE_LIMIT, 30 * 86_400)) {
      fail('DECLINE_LIMIT', 'You’ve declined the delivery price twice on this deal. Pay the total shown, or cancel the deal at no cost.');
    }
    // The seller gets a day to answer, so the deal doesn't run out while they choose again.
    const moreTime = declining && agreement.payBy && Date.parse(agreement.payBy) < Date.now() + 86_400_000 ? { payBy: new Date(Date.now() + 86_400_000).toISOString() } : {};
    // On a deal with the buyer's own address, declining the seller's new price sends delivery back to the seller.
    if (!await updateAgreementIf(client, { id: agreement.id, amount: item, deliveryFee: null, deliveryQuote: null, deliveryFeeState: null, deliveryBookedPrice: null,
      deliveryMethod: null, deliveryParcelConfirmed: null, ...((agreement as any).deliveryDropoff ? { deliveryChoice: null } : {}), ...moreTime, lastUpdatedBy: sub } as any, { status: { eq: 'AWAITING_FUNDING' } })) fail('TOO_LATE', 'Delivery can only be changed before you pay.');
    if (agreement.recipientId) await createActivityRecord(client, agreement.recipientId, 'DELIVERY', declining ? 'Buyer declined the delivery price' : 'Courier delivery removed',
      declining ? 'The buyer did not agree to the delivery price. Choose a cheaper way to deliver, or cancel the deal.' : 'The buyer removed courier delivery from this deal before paying. Agree with them how the item will reach them.', agreement.id, undefined, agreement.description);
    return { amount: item, deliveryFee: 0 };
  }
  // On a deal the buyer gave their address for, the seller picks the courier; the buyer reviews it and pays.
  if ((agreement as any).deliveryDropoff && !agreement.storefrontListingId && !agreement.paymentLinkId) fail('SELLER_PICKS_DELIVERY', 'The seller chooses the courier for this deal. You’ll see the price before you pay.');
  const contexts: CommitContext[] = [{ k: 'agreement', id: agreement.id }];
  if (agreement.storefrontListingId) contexts.push({ k: 'listing', id: agreement.storefrontListingId, n: agreement.storefrontQuantity ?? 1 });
  if (agreement.paymentLinkId) contexts.push({ k: 'paymentLink', id: agreement.paymentLinkId });
  const { fields } = quoteCommitFields(env.HANDOVER_CODE_KEY, p.quoteToken, { contexts, buyer: sub, seller: agreement.recipientId!, pickup: await pickupForAgreement(agreement), itemNgn: item });
  if (!await updateAgreementIf(client, { id: agreement.id, ...fields, lastUpdatedBy: sub } as any, { status: { eq: 'AWAITING_FUNDING' } })) fail('TOO_LATE', 'Delivery can only be chosen before you pay.');
  // Kept (sealed) so the buyer's next checkout offers this address instead of asking again.
  await client.models.User.update({ id: sub, savedDropoff: fields.deliveryDropoff } as any).catch(() => undefined);
  return { amount: fields.amount, deliveryFee: fields.deliveryFee, itemAmount: item };
}

/** A courier that could not give a price is left out of the list; the reason is kept so it can be fixed. No addresses. */
function logCourierFailures(couriers: { name: string }[], results: PromiseSettledResult<unknown>[]) {
  results.forEach((r, i) => {
    if (r.status !== 'rejected') return;
    const provider = couriers[i]?.name ?? 'unknown', reason = String((r.reason as Error)?.message ?? r.reason).slice(0, 300);
    logger.warn('courier quote failed', { provider, reason });
    // An empty courier account stops every price from that courier until someone tops it up.
    if (/wallet|insufficient (balance|fund)/i.test(reason)) void courierWalletLow(client, provider, 'none').catch(() => undefined);
  });
}

/**
 * On a deal that did not come from a shop: the seller says where a courier collects from and how heavy the parcel is,
 * so the buyer can see a courier price and add it before paying. Only before payment, and not once the buyer has
 * already chosen a price worked out from the old address.
 */
async function setPickup(sub: string, agreementId: string, p: any) {
  const { data: a } = await client.models.Agreement.get({ id: agreementId });
  if (!a || sellerOfDeal(a) !== sub) fail('NOT_FOUND');
  const agreement: any = a;
  // Taking the offer off is always allowed before payment; putting it on follows the one shared rule.
  const refusal = courierOfferRefusal(agreement);
  if (refusal && !(p.clear === true && refusal.code === 'ABROAD_PRICED_AFTER_ADDRESS')) fail(refusal.code, refusal.message);
  if (p.clear === true) {
    await client.models.Agreement.update({ id: agreement.id, deliveryPickup: null, deliveryParcel: null, lastUpdatedBy: sub } as any);
    return { courierOffered: false };
  }
  const pickup = await sellerPickup(sub, p), parcel = cleanParcel(p);
  await client.models.Agreement.update({ id: agreement.id, deliveryPickup: JSON.stringify(pickup), deliveryParcel: JSON.stringify(parcel), deliveryParcelConfirmed: true, lastUpdatedBy: sub } as any);
  const buyerId = agreement.senderId ?? (agreement.initiatorRole === 'SENDER' ? agreement.initiatorId : null);
  if (buyerId) await createActivityRecord(client, buyerId, 'DELIVERY', 'Courier delivery available', 'The seller can send this by courier. See the price and add it before you pay.', agreement.id, undefined, agreement.description);
  return { courierOffered: true };
}

// ---------- the seller prices delivery to the buyer's (hidden) address, before the buyer pays ----------

const OPEN_FOR_DELIVERY_CHOICE = ['AWAITING_RECIPIENT', 'AWAITING_FUNDING'];
/** "Still before payment" as a write condition. The data API has no `in` operator, so it is spelled out. */
const stillOpenForChoice = { or: OPEN_FOR_DELIVERY_CHOICE.map(status => ({ status: { eq: status } })) };
const isAbroad = (d: any) => !!d?.country && d.country !== 'NG';
const naira = (n: number) => `₦${Number(n).toLocaleString('en-NG', { minimumFractionDigits: Number.isInteger(Number(n)) ? 0 : 2, maximumFractionDigits: 2 })}`;
/** How many times a buyer may change their delivery address on one deal before paying. */
const ADDRESS_CHANGE_LIMIT = 3;
/** With no courier for the route, a seller's own-rider fee may be up to this. */
const OWN_RIDER_FALLBACK_CAP = 5_000;
/**
 * The most a seller may charge for their own rider on this deal: the cheapest courier price they were just shown
 * (so it is never dearer than a courier), signed so it can't be raised. Valid for 30 minutes.
 */
const capSig = (body: string) => createHmac('sha256', env.HANDOVER_CODE_KEY).update(`own-rider-cap:${body}`).digest('base64url');
function signRiderCap(agreementId: string, sellerId: string, cap: number) {
  const body = Buffer.from(JSON.stringify({ id: agreementId, s: sellerId, cap, exp: Date.now() + 30 * 60_000 })).toString('base64url');
  return `${body}.${capSig(body)}`;
}
function riderCapFrom(token: unknown, agreementId: string, sellerId: string): number {
  const [body, sig] = String(token ?? '').split('.');
  const want = body ? capSig(body) : '';
  if (!body || !sig || sig.length !== want.length || !timingSafeEqual(Buffer.from(sig), Buffer.from(want))) fail('PRICES_NEEDED', 'See the courier prices first, then set your rider’s fee.');
  const c = JSON.parse(Buffer.from(body, 'base64url').toString());
  if (c.id !== agreementId || c.s !== sellerId) fail('PRICES_NEEDED', 'See the courier prices first, then set your rider’s fee.');
  if (!(c.exp > Date.now())) fail('PRICES_EXPIRED', 'Those prices are old. Check courier prices again, then set your rider’s fee.');
  return Number(c.cap);
}

/** Carriers a seller may price themselves for a parcel going abroad, when no courier partner gives prices for the route. */
const MANUAL_CARRIERS: Record<string, string> = { DHL: 'DHL Express', UPS: 'UPS', FEDEX: 'FedEx' };

/** The deal, checked as one the caller sells and whose delivery can still be chosen. */
async function dealForSellerChoice(sub: string, agreementId: string) {
  const { data: a } = await client.models.Agreement.get({ id: agreementId });
  if (!a || sellerOfDeal(a) !== sub) fail('NOT_FOUND');
  const agreement: any = a;
  if (!OPEN_FOR_DELIVERY_CHOICE.includes(agreement.status)) fail('TOO_LATE', 'Delivery can only be chosen before the buyer pays.');
  if (agreement.storefrontListingId || agreement.paymentLinkId) fail('USE_SHOP_PICKUP', 'On shop orders and payment links the buyer chooses delivery at checkout.');
  if (agreement.disbursementType !== 'ONE_TIME' || agreement.currency !== 'NGN' || agreement.serviceKind || !isGoods(agreement)) fail('COURIER_NOT_OFFERED', 'Courier delivery is for one-off sales of physical goods.');
  return agreement;
}

async function paymentStarted(agreementId: string) {
  const txs = await listAll<any>((nextToken) => client.models.Transaction.transactionsByAgreement({ agreementId: agreementId }, { nextToken }));
  if (txs.some(t => t.status === 'SUCCESSFUL')) return true;
  const pending = txs.filter(t => t.status === 'PENDING');
  const cutoff = Date.now() - CHECKOUT_EDIT_LOCK_MS;
  if (pending.some(t => !Number.isFinite(Date.parse(t.createdAt)) || Date.parse(t.createdAt) > cutoff)) return true;
  for (const tx of pending) {
    // If a provider confirmation won the race, the conditional update fails and the delivery change stops.
    await moneyUpdate(client, 'Transaction', { id: tx.id, status: 'CANCELLED', lastUpdatedBy: EXPIRED_CHECKOUT_ACTOR },
      { status: { eq: 'PENDING' } }).catch(() => fail('PAYMENT_STARTED', 'The payment changed. Refresh the deal before changing delivery.'));
  }
  return false;
}

/**
 * Courier prices from the seller's pickup to the buyer's address. The address never leaves the server: each price is
 * signed with a hash of it, and the seller sees the area only.
 */
async function sellerQuotes(sub: string, agreementId: string, p: any) {
  if (!await withinRateLimit('delivery-seller-quotes', sub, 30, 3600)) fail('RATE_LIMITED', 'Too many price checks. Try again in a little while.');
  const a = await dealForSellerChoice(sub, agreementId);
  const dropoff = openAddress(env.HANDOVER_CODE_KEY, a.deliveryDropoff);
  if (!dropoff || !a.senderId) fail('NO_BUYER_ADDRESS', 'The buyer hasn’t added a delivery address yet. You’ll be told when they do.');
  const pickup = await sellerPickup(sub, p), parcel = cleanParcel(p), item = itemAmountOf(a), abroad = isAbroad(dropoff);
  const couriers = (await availableCouriers()).filter(cp => !abroad || cp.capabilities?.international === true);
  const results = await Promise.allSettled(couriers.map(cp => cp.quote(pickup, dropoff!, parcel.weightKg, item, parcel.dims)));
  logCourierFailures(couriers, results);
  const routed = routeQuotes({
    quotes: results.flatMap(r => r.status === 'fulfilled' ? r.value : []).filter(q => Number.isFinite(q.price) && q.price > 0),
    capabilities: name => couriers.find(cp => cp.name === name)?.capabilities,
    valueNgn: item, deliveryClass: deliveryClassOf(a), sort: parseSort(p.sort), unknownCapNgn: unknownCapFrom(), optionalCover: p.withCover === true, markupNgn: deliveryMarkupFrom(),
  });
  const ph = pickupHash(env.HANDOVER_CODE_KEY, pickup), sealed = sealDropoff(env.HANDOVER_CODE_KEY, dropoff!);
  if (!abroad && routed.quotes.length) await recordDeliveryPrice(pickup.state, dropoff!.state, Math.min(...routed.quotes.map(q => q.totalNgn)));
  // The most the buyer said they'd pay for delivery: dearer prices are shown but can't be chosen.
  const maxFee = Number(a.maxDeliveryFee) > 0 ? Number(a.maxDeliveryFee) : null;
  const quotes = routed.quotes.map(q => ({
    provider: q.provider, ...label(q), etaHours: q.etaHours ?? null, price: q.totalNgn, coverNgn: q.coverNgn, tags: (q as any).tags ?? [],
    overBuyerMax: maxFee != null && q.totalNgn > maxFee,
    quoteToken: signPrequote(env.HANDOVER_CODE_KEY, { k: 'agreement', id: a.id, n: 1, b: a.senderId, s: sub, by: 'S', dh: sealed.dh, dropoff: sealed.dropoff, provider: q.provider, service: q.serviceName,
      price: q.price, cover: q.coverNgn ?? 0, markup: q.markupNgn ?? 0, eta: q.etaHours, weightKg: parcel.weightKg, dims: parcel.dims, ph, val: item }, q.expiresAt),
  }));
  const riderCap = Math.min(quotes.length ? Math.min(...quotes.map(q => q.price)) : OWN_RIDER_FALLBACK_CAP, maxFee ?? Infinity);
  return {
    quotes, itemNgn: item, area: a.deliveryDropoffArea ?? dropoffArea(dropoff!), abroad, buyerMaxFee: maxFee,
    // "Deliver it myself" may carry a fee for the seller's own rider: up to the cheapest courier (or ₦5,000 with none),
    // and never above the buyer's maximum.
    riderFeeCap: abroad ? null : riderCap,
    riderCapToken: abroad ? null : signRiderCap(a.id, sub, riderCap),
    // Abroad with no courier partner pricing the route: the seller gets a DHL, UPS or FedEx price themselves.
    manualAllowed: abroad, manualCarriers: abroad ? Object.entries(MANUAL_CARRIERS).map(([id, name]) => ({ id, name })) : [],
    unavailable: results.filter(r => r.status === 'rejected').length, hidden: routed.hidden,
    noCourier: !quotes.length ? (abroad ? 'No courier partner prices this route yet. Get a DHL, UPS or FedEx price and enter it, or cancel.'
      : 'No courier delivers this route right now. Deliver it yourself (by hand, rider or bus), or try again later.') : null,
  };
}

/**
 * The seller's choice, before the buyer pays: a courier price (added to what the buyer pays), a carrier price they got
 * themselves for a parcel going abroad, or delivering it themselves (nothing added). The buyer reviews the total
 * before paying, and may cancel instead.
 */
async function sellerChooseDelivery(sub: string, agreementId: string, p: any) {
  const a = await dealForSellerChoice(sub, agreementId);
  if (await paymentStarted(a.id)) fail('PAYMENT_STARTED', 'The buyer has started paying, so delivery can’t be changed now.');
  const dropoff = openAddress(env.HANDOVER_CODE_KEY, a.deliveryDropoff), item = itemAmountOf(a), abroad = isAbroad(dropoff);
  const cond = stillOpenForChoice as any;
  const before = deliveryFeeOf(a), now = new Date();
  // The buyer gets back the time the seller took: at least a day to review and pay from the moment a price is set.
  const payBy = a.status === 'AWAITING_FUNDING' && a.payBy && Date.parse(a.payBy) < now.getTime() + 86_400_000 ? new Date(now.getTime() + 86_400_000).toISOString() : undefined;
  // A new price after the buyer had already been offered one (they changed address, or the seller changes their mind
  // after accepting) is a change the buyer may decline before paying. The seller's first choice while accepting is not.
  const repriced = !!a.deliveryChoice || (a.initiatorRole === 'SENDER' && a.status === 'AWAITING_FUNDING');
  let fields: Record<string, unknown>, text: string, fee = 0;
  if (p.self === true) {
    if (abroad) fail('SELF_NOT_ABROAD', 'For a parcel going abroad, add a DHL, UPS or FedEx price.');
    const riderFee = Math.round(Number(p.riderFee ?? 0) * 100) / 100;
    if (!(riderFee >= 0)) fail('INVALID_PRICE', 'Enter your rider’s fee in naira, or leave it at ₦0.');
    if (riderFee > 0) {
      // A fee for the seller's own rider, paid by the buyer: never dearer than the cheapest courier they were shown.
      const cap = riderCapFrom(p.riderCapToken, a.id, sub);
      if (riderFee > cap) fail('PRICE_TOO_HIGH', `Your rider’s fee can be at most ${naira(cap)} (the cheapest courier for this route).`);
      fee = riderFee;
      fields = { amount: fromKobo(toKobo(item) + toKobo(riderFee)), deliveryFee: riderFee, deliveryFeeState: 'SELLER_SHIPS', deliveryBookedPrice: null, deliveryMethod: null, deliveryChoice: 'SELF', deliveryParcelConfirmed: true,
        deliveryQuote: JSON.stringify({ provider: 'own_rider', service: 'Seller’s own rider', price: riderFee, cover: 0, markup: 0, dropoffArea: a.deliveryDropoffArea ?? null, sellerId: sub, chosenBy: 'SELLER', changedBySeller: repriced, quotedAt: now.toISOString() }) };
      text = `The seller will send it with their own rider for ${naira(riderFee)}. It is paid to them only once it reaches you; otherwise it comes back to you.`;
    } else {
      fields = { amount: item, deliveryFee: null, deliveryQuote: null, deliveryFeeState: null, deliveryBookedPrice: null, deliveryMethod: null, deliveryChoice: 'SELF', deliveryParcelConfirmed: true };
      text = 'The seller will deliver it themselves, so there’s no delivery fee. They’ll see your address after you pay, to bring it to you.';
    }
  } else if (p.manual) {
    if (!abroad) fail('MANUAL_ABROAD_ONLY', 'Choose one of the courier prices, or deliver it yourself.');
    const m = p.manual, carrier = String(m.carrier ?? '').toUpperCase();
    if (!MANUAL_CARRIERS[carrier]) fail('INVALID_COURIER', 'Choose DHL, UPS or FedEx.');
    const price = Math.round(Number(m.priceNgn) * 100) / 100, etaDays = Math.round(Number(m.etaDays));
    if (!(price >= 5000)) fail('INVALID_PRICE', 'Enter the carrier’s price in naira (at least ₦5,000).');
    // Shipping abroad often costs more than a cheap item, so the limit is generous: it only stops a typo or an
    // obviously inflated price. The buyer still sees it (with the screenshot) and can cancel instead of paying.
    if (price > Math.max(item * 3, 250_000)) fail('PRICE_TOO_HIGH', 'That price looks too high. Check it against the carrier’s quote, or contact Cleer support.');
    if (!(etaDays >= 1 && etaDays <= 30)) fail('INVALID_ETA', 'Enter how many days the carrier says delivery takes (1 to 30).');
    const contents = cleanContents(m.contents);
    if (m.exportAllowed !== true) fail('EXPORT_CONFIRM', 'Confirm the item is allowed to leave Nigeria and be flown to the buyer’s country.');
    const evidence = String(m.evidenceKey ?? '');
    if (!evidence) fail('EVIDENCE_REQUIRED', 'Add a screenshot of the carrier’s price.');
    await assertOwnUploads(client, sub, 'deliveries', [evidence]);
    const parcel = cleanParcel(p), pickup = await sellerPickup(sub, p);
    fee = price;
    fields = { amount: fromKobo(toKobo(item) + toKobo(price)), deliveryFee: price, deliveryFeeState: 'SELLER_SHIPS', deliveryBookedPrice: null, deliveryMethod: 'COURIER', deliveryChoice: 'COURIER',
      deliveryPickup: JSON.stringify(pickup), deliveryParcel: JSON.stringify(parcel), deliveryParcelConfirmed: true,
      deliveryQuote: JSON.stringify({ provider: `manual:${carrier}`, service: MANUAL_CARRIERS[carrier], price, cover: 0, markup: 0, eta: etaDays * 24, weightKg: parcel.weightKg, dims: parcel.dims ?? null,
        dropoffArea: a.deliveryDropoffArea ?? null, sellerId: sub, chosenBy: 'SELLER', enteredBySeller: true, evidenceKey: evidence, contents, changedBySeller: repriced, quotedAt: now.toISOString() }) };
    text = `The seller will send it by ${MANUAL_CARRIERS[carrier]} (about ${etaDays} days) for ${naira(price)}, a price they got from the carrier. Import duty and taxes are paid by the receiver on arrival.`;
  } else {
    if (abroad && !p.quoteToken) fail('QUOTE_REQUIRED', 'Choose a price.');
    const pickup = await sellerPickup(sub, { ...p, saveAsDefault: false });
    const { fields: f } = quoteCommitFields(env.HANDOVER_CODE_KEY, p.quoteToken, { contexts: [{ k: 'agreement', id: a.id }], buyer: a.senderId, seller: sub, pickup, itemNgn: item, by: 'SELLER', dropoff, weightKg: Number(p.weightKg) || undefined });
    const parcel = cleanParcel(p);
    fee = Number(f.deliveryFee);
    if (Number(a.maxDeliveryFee) > 0 && fee > Number(a.maxDeliveryFee)) fail('OVER_BUYER_MAX', `The buyer will pay at most ${naira(Number(a.maxDeliveryFee))} for delivery. Choose a cheaper courier, deliver it yourself, or cancel.`);
    const q = JSON.parse(f.deliveryQuote as string);
    fields = { ...f, deliveryPickup: JSON.stringify(pickup), deliveryParcel: JSON.stringify(parcel), deliveryParcelConfirmed: true,
      deliveryQuote: JSON.stringify({ ...q, changedBySeller: repriced }) };
    text = `The seller chose ${courierName({ method: 'COURIER', provider: q.provider, providerRef: 'quote' }) ?? 'a courier'} (${q.service}) for ${naira(fee)}. This price is held for you: if the courier costs more on the day, the seller pays the difference.`;
  }
  if (!await updateAgreementIf(client, { id: a.id, ...fields, ...(payBy ? { payBy } : {}), lastUpdatedBy: sub } as any, cond)) fail('TOO_LATE', 'Delivery can only be chosen before the buyer pays.');
  const amount = Number((fields as any).amount);
  // The seller already tapped Accept (that put them on the deal): choosing delivery finishes accepting it, and the
  // buyer gets one message with the delivery and the total.
  if (await finishAcceptanceAfterDeliveryChoice(client, { ...a, ...fields }, sub)) {
    return { deliveryChoice: (fields as any).deliveryChoice, deliveryFee: fee, amount, itemAmount: item, accepted: true };
  }
  // Otherwise the buyer is told only once the deal is accepted (acceptance sends its own message with the total).
  if (a.senderId && (a.acceptedAt || a.initiatorRole === 'RECIPIENT')) {
    await createActivityRecord(client, a.senderId, 'DELIVERY', repriced || before ? 'Delivery price updated' : 'Delivery chosen',
      `${text} You pay ${naira(amount)} plus the payment fee. Review it before you pay.`, a.id, undefined, a.description);
  }
  return { deliveryChoice: (fields as any).deliveryChoice, deliveryFee: fee, amount, itemAmount: item };
}

/** What the parcel holds, for the carrier's customs form. The declared value is the item price: nothing lower. */
function cleanContents(c: any) {
  const description = String(c?.description ?? '').trim().slice(0, 120), category = String(c?.category ?? '').trim().slice(0, 40), quantity = Math.round(Number(c?.quantity ?? 1));
  if (description.length < 3) fail('CONTENTS_REQUIRED', 'Describe what is in the parcel, for customs.');
  if (!(quantity >= 1 && quantity <= 999)) fail('CONTENTS_REQUIRED', 'Enter how many items are in the parcel.');
  if (BLOCKED_ABROAD.has(category)) fail('NOT_ALLOWED_ABROAD', 'Carriers don’t fly this kind of item abroad. Choose another way or cancel.');
  return { description, category, quantity };
}
/** Kinds of goods couriers refuse to fly out of Nigeria (dangerous goods, perishables, money and valuables, export-banned items). */
const BLOCKED_ABROAD = new Set(['batteries', 'liquids', 'perfume', 'food', 'cash', 'jewellery', 'export_banned']);

/**
 * The buyer's delivery address before they pay: on a deal a seller sent them, or a change to the one they gave. It is
 * checked now, the same way couriers check it, so nothing fails at booking. A change clears any price the seller
 * picked for the old address; the seller picks again and the buyer reviews again.
 */
async function setDropoff(sub: string, agreementId: string, p: any) {
  const { data: a } = await client.models.Agreement.get({ id: agreementId });
  if (!a || !isBuyer(a, sub)) fail('NOT_FOUND');
  const agreement: any = a;
  if (!OPEN_FOR_DELIVERY_CHOICE.includes(agreement.status)) fail('TOO_LATE', 'The address can only be changed before you pay.');
  if (agreement.storefrontListingId || agreement.paymentLinkId) fail('USE_CHECKOUT', 'Change the address in delivery prices instead.');
  if (agreement.disbursementType !== 'ONE_TIME' || !isGoods(agreement)) fail('COURIER_NOT_OFFERED', 'Delivery addresses are for one-off sales of physical goods.');
  if (await paymentStarted(agreement.id)) fail('PAYMENT_STARTED', 'A payment has already started, so the address can’t be changed now.');
  const abroad = agreement.goodsDestination === 'shippedAbroad';
  const changed = !!agreement.deliveryDropoff;
  // Each change sends delivery back to the seller to price again, so the buyer can change it a few times only.
  if (changed && Number(agreement.addressChanges ?? 0) >= ADDRESS_CHANGE_LIMIT) fail('ADDRESS_CHANGE_LIMIT', `The address has been changed ${ADDRESS_CHANGE_LIMIT} times on this deal. Cancel and start a new one if it needs to change again.`);
  const { data: me } = await client.models.User.get({ id: sub });
  const dropoff = dropoffPlace(p.dropoff, { abroad, phoneFallback: me?.phoneNumber });
  const item = itemAmountOf(agreement);
  // "Deliver it myself" for free still stands for a new address in the same state. A move to another state, or a
  // fee for the seller's rider (priced for the old address), sends it back to the seller like any courier price.
  const keepSelf = agreement.deliveryChoice === 'SELF' && !abroad && !(Number(agreement.deliveryFee) > 0)
    && (!changed || agreement.deliveryDropoffArea === dropoffArea(dropoff));
  const now = Date.now();
  const fields = {
    deliveryDropoff: sealAddress(env.HANDOVER_CODE_KEY, dropoff), deliveryDropoffArea: dropoffArea(dropoff),
    ...(changed ? { addressChanges: Number(agreement.addressChanges ?? 0) + 1 } : {}),
    ...(keepSelf ? {} : { amount: item, deliveryFee: null, deliveryQuote: null, deliveryFeeState: null, deliveryBookedPrice: null, deliveryMethod: null, deliveryChoice: null }),
    // The seller now has to choose again: the buyer's time to pay doesn't run out while it's the seller's turn.
    ...(agreement.status === 'AWAITING_FUNDING' && agreement.payBy && Date.parse(agreement.payBy) < now + 86_400_000 ? { payBy: new Date(now + 86_400_000).toISOString() } : {}),
  };
  if (!await updateAgreementIf(client, { id: agreement.id, ...fields, lastUpdatedBy: sub } as any, stillOpenForChoice as any)) fail('TOO_LATE');
  const sellerId = sellerOfDeal(agreement);
  if (sellerId && sellerId !== sub) {
    // The seller is always told; whether they must choose again depends on what they had chosen.
    const area = dropoffArea(dropoff);
    const [heading, text] = keepSelf && changed ? ['Delivery address changed', `The buyer changed the delivery address, still in ${area}. You said you’d deliver it yourself: that still stands.`]
      : keepSelf ? ['Delivery address added', `The buyer added where it goes (${area}). You said you’d deliver it yourself: that still stands.`]
      : changed ? ['Choose delivery again', `The buyer changed the delivery address (now ${area}), so the delivery you chose no longer applies. Choose a courier price again, or deliver it yourself, so they can pay.`]
      : ['Choose delivery', `The buyer added where it goes (${area}). Choose a courier price, or deliver it yourself, so they can pay.`];
    await createActivityRecord(client, sellerId, 'DELIVERY', heading, text, agreement.id, undefined, agreement.description);
  }
  return { area: dropoffArea(dropoff), deliveryChoice: (fields as any).deliveryChoice === null ? null : agreement.deliveryChoice ?? null, amount: (fields as any).amount ?? agreement.amount };
}

/** The pickup a seller gave: a new address (kept for their future deals unless they say not to), or their saved one. */
async function sellerPickup(sub: string, p: any) {
  if (p.useSaved === true) {
    const saved = storedPlace(((await client.models.User.get({ id: sub })).data as any)?.courierPickup);
    if (!saved) fail('NO_SAVED_PICKUP', 'You have no saved pickup address. Enter one.');
    return saved!;
  }
  const pickup = cleanPickup(p.pickup);
  if (p.saveAsDefault !== false) await client.models.User.update({ id: sub, courierPickup: JSON.stringify(pickup) } as any);
  return pickup;
}

/** The caller's own saved pickup address, to save a new one, or to remove it. Only ever shown to its owner. */
async function myPickup(sub: string, p: any) {
  if (p.clear === true) await client.models.User.update({ id: sub, courierPickup: null } as any);
  else if (p.pickup) await client.models.User.update({ id: sub, courierPickup: JSON.stringify(cleanPickup(p.pickup)) } as any);
  const saved = storedPlace(((await client.models.User.get({ id: sub })).data as any)?.courierPickup);
  return { saved: !!saved, address: saved?.address ?? null, name: saved?.name ?? null };
}

/**
 * The buyer chose a courier price for a parcel size they guessed (Send funds). The seller, who has the item, confirms
 * it or corrects it. A correction re-prices the same courier service; the deal is not paid yet, so the buyer sees the
 * new total before paying. If that courier no longer serves it, delivery comes off and the buyer chooses again.
 */
async function confirmParcel(sub: string, agreementId: string, p: any) {
  const { data: a } = await client.models.Agreement.get({ id: agreementId });
  if (!a || a.recipientId !== sub) fail('NOT_FOUND');
  const agreement: any = a, chosen = paidQuoteOf(agreement);
  if (agreement.status !== 'AWAITING_FUNDING') fail('TOO_LATE', 'The parcel can only be changed before the buyer pays.');
  if (agreement.deliveryFeeState !== 'QUOTED' || !chosen) fail('NO_PAID_DELIVERY', 'The buyer has not chosen courier delivery on this deal.');
  const pickup = p.pickup || p.useSaved ? await sellerPickup(sub, p) : await pickupForAgreement(agreement);
  if (!pickup) fail('COURIER_NOT_SET_UP', 'Enter where the courier collects from.');
  const parcel = p.weightKg == null ? { weightKg: chosen.weightKg, dims: chosen.dims ?? undefined } : cleanParcel(p);
  const sameParcel = Math.round(parcel.weightKg * 100) === Math.round(chosen.weightKg * 100) && JSON.stringify(parcel.dims ?? null) === JSON.stringify(chosen.dims ?? null);
  const samePickup = pickupHash(env.HANDOVER_CODE_KEY, pickup!) === pickupHash(env.HANDOVER_CODE_KEY, (await pickupForAgreement(agreement)) ?? pickup!);
  if (sameParcel && samePickup) {
    await client.models.Agreement.update({ id: agreement.id, deliveryParcelConfirmed: true, lastUpdatedBy: sub } as any);
    return { confirmed: true, changed: false, deliveryFee: agreement.deliveryFee };
  }
  const txs = await listAll<any>((nextToken) => client.models.Transaction.transactionsByAgreement({ agreementId: agreement.id }, { nextToken }));
  if (txs.some(t => t.status === 'PENDING' || t.status === 'SUCCESSFUL')) fail('PAYMENT_STARTED', 'The buyer has started paying, so the parcel cannot be changed now.');
  const item = itemAmountOf(agreement), couriers = await availableCouriers();
  const results = await Promise.allSettled(couriers.map(cp => cp.quote(pickup!, chosen.dropoff, parcel.weightKg, item, parcel.dims)));
  logCourierFailures(couriers, results);
  const routed = routeQuotes({
    quotes: results.flatMap(r => r.status === 'fulfilled' ? r.value : []).filter(q => Number.isFinite(q.price) && q.price > 0),
    capabilities: name => couriers.find(cp => cp.name === name)?.capabilities,
    valueNgn: item, deliveryClass: deliveryClassOf(agreement), sort: parseSort(undefined), unknownCapNgn: unknownCapFrom(), optionalCover: (chosen.cover ?? 0) > 0, markupNgn: deliveryMarkupFrom(),
  });
  const same = routed.quotes.find(q => q.provider === chosen.provider && q.serviceName === chosen.service);
  const base = { deliveryPickup: JSON.stringify(pickup), deliveryParcel: JSON.stringify(parcel), deliveryParcelConfirmed: true, lastUpdatedBy: sub };
  const naira = (n: number) => `₦${n.toLocaleString('en-NG')}`;
  if (!same) {
    if (!await updateAgreementIf(client, { id: agreement.id, ...base, amount: item, deliveryFee: null, deliveryQuote: null, deliveryFeeState: null, deliveryBookedPrice: null } as any, { status: { eq: 'AWAITING_FUNDING' } })) fail('TOO_LATE');
    if (agreement.senderId) await createActivityRecord(client, agreement.senderId, 'DELIVERY', 'Choose delivery again', 'The seller corrected the parcel size and the courier you chose no longer covers it. Open the deal to see today’s courier prices before you pay.', agreement.id, undefined, agreement.description);
    return { confirmed: true, changed: true, deliveryFee: 0 };
  }
  const deliveryFee = same.totalNgn, amount = fromKobo(toKobo(item) + toKobo(deliveryFee));
  const deliveryQuote = JSON.stringify({ ...chosen, price: same.price, cover: same.coverNgn ?? 0, markup: same.markupNgn ?? 0, eta: same.etaHours ?? null, weightKg: parcel.weightKg, dims: parcel.dims ?? null, changedBySeller: true, quotedAt: new Date().toISOString() });
  if (!await updateAgreementIf(client, { id: agreement.id, ...base, amount, deliveryFee, deliveryQuote } as any, { status: { eq: 'AWAITING_FUNDING' } })) fail('TOO_LATE');
  if (agreement.senderId && toKobo(deliveryFee) !== toKobo(agreement.deliveryFee)) {
    await createActivityRecord(client, agreement.senderId, 'DELIVERY', 'Delivery price updated', `The seller corrected the parcel size, so delivery is now ${naira(deliveryFee)} (it was ${naira(agreement.deliveryFee)}). You pay ${naira(amount)} plus the payment fee, or you can remove courier delivery.`, agreement.id, undefined, agreement.description);
  }
  return { confirmed: true, changed: true, deliveryFee };
}

/** What is kept of an address on the delivery record: where, not the phone number, which only the courier needs. */
function savedPlace(p: { name: string; address?: string; state?: string; lat?: number; lng?: number }) {
  return Object.fromEntries(Object.entries({ name: p.name, address: p.address, state: p.state, lat: p.lat, lng: p.lng }).filter(([, v]) => v !== undefined));
}

/**
 * The rider's link on WhatsApp as well as by SMS, when Cleer's WhatsApp line is switched on. A business can only start
 * a WhatsApp chat with an approved template, so this uses the same one as deal updates
 * ("Hi {{1}}, Cleer update: {{2}}. {{3}} ..."). Returns false when WhatsApp is off or the message could not be sent;
 * the sender can still pass the link on from their own WhatsApp.
 */
async function bestEffortRiderWhatsApp(phone: string, name: unknown, ref: string, text: string) {
  // On only when this function was given a template id (see resource.ts).
  if (!/^[A-Za-z0-9-]{4,64}$/.test(process.env.WA_TPL_UPDATE ?? '')) return false;
  try {
    await sendTermiiWhatsAppTemplate(phone, process.env.WA_TPL_UPDATE!, { '1': String(name ?? 'there').trim().split(/\s+/)[0].slice(0, 40) || 'there', '2': `delivery ${ref}`.trim(), '3': text.slice(0, 250) });
    return true;
  } catch { logger.warn('Rider WhatsApp unavailable; SMS and the in-app link remain'); return false; }
}
