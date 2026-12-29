import { claimHeldDelivery } from './held-rider-fee';
/**
 * What each kind of delivery supports, in one place.
 *
 * Every code path that changes a delivery asks here: delivery-action (and through its `actions` list, the app's
 * delivery screen), the rider gateway and rider web page, courier status sync, the trusted-person link and admin.
 * Nothing is decided by "not X and not Y": a kind, action or status change that is not listed is refused, so a new
 * delivery type or action starts with nothing allowed instead of everything.
 */

export const KINDS = ['MEETUP', 'RIDER', 'COURIER_BOOKED', 'COURIER_PRACTICE', 'OWN_WAYBILL', 'BUS', 'UNKNOWN'] as const;
export type Kind = typeof KINDS[number];
/** How delivery is proven: a code a person types at handover, the courier's own record, or only the buyer's word. */
export type Proof = 'CODE' | 'COURIER_RECORD' | 'BUYER_ONLY';
export type Role = 'SELLER' | 'BUYER' | 'STAFF';
export type Status = 'CREATED' | 'BOOKED' | 'PICKED_UP' | 'IN_TRANSIT' | 'AT_PARK' | 'OUT_FOR_DELIVERY' | 'DELIVERED' | 'CONFIRMED' | 'ISSUE' | 'FAILED' | 'CANCELLED' | 'RETURNING' | 'RETURNED';

/** Couriers Cleer books and that report delivery themselves. The practice courier ('mock') is never one of them. */
const BOOKED_COURIERS = new Set(['fez', 'shipbubble', 'dellyman']);
/**
 * Couriers confirmed to give the full price back to Cleer's courier account when a booking is cancelled before pickup.
 * Only these can be cancelled in the app; for the rest the seller reports a problem and staff close the booking with
 * the courier (the cost stays paid). Add a courier here only after checking a real cancelled booking's refund.
 */
export const CANCEL_REFUND_VERIFIED = new Set<string>([]);

/**
 * The kind of a delivery. Stamped on the Shipment when it is created; older rows are read from stored facts only
 * (never from settings, which can change while a parcel is moving). Anything that does not match exactly is UNKNOWN:
 * it can be viewed and reported on, never moved on or released automatically.
 */
export function kindOf(s: any): Kind {
  if (!s) return 'UNKNOWN';
  if (typeof s.kind === 'string' && (KINDS as readonly string[]).includes(s.kind)) return s.kind as Kind;
  switch (s.method) {
    case 'MEETUP': return 'MEETUP';
    case 'RIDER': return 'RIDER';
    case 'BUS': return 'BUS';
    case 'COURIER':
      // Seller typed their own courier's waybill. A carrier name like "fez" typed here is still the seller's own booking.
      if (s.externalTracking === true) return s.providerRef ? 'UNKNOWN' : 'OWN_WAYBILL';
      // Booked through Cleer: the courier gave a reference, and no waybill was typed by anyone.
      if (typeof s.providerRef !== 'string' || !s.providerRef || s.waybillNumber) return 'UNKNOWN';
      if (s.provider === 'mock') return 'COURIER_PRACTICE';
      return BOOKED_COURIERS.has(s.provider) ? 'COURIER_BOOKED' : 'UNKNOWN';
    default: return 'UNKNOWN';
  }
}

const CLEER_CARRIED: readonly Kind[] = ['RIDER', 'COURIER_BOOKED', 'COURIER_PRACTICE'];
const MOVED_STATUSES: readonly string[] = ['PICKED_UP', 'IN_TRANSIT', 'AT_PARK', 'OUT_FOR_DELIVERY', 'DELIVERED', 'CONFIRMED'];
/**
 * True only when Cleer's own record shows the item has moved: a rider or courier that reports to Cleer. A link
 * holder's word, a bus, or the seller's own waybill can never prove it, so they never release money on their own.
 */
export function cleerWitnessedMove(s: any): boolean {
  return !!s && CLEER_CARRIED.includes(kindOf(s)) && MOVED_STATUSES.includes(s.status);
}

// The practice courier has no person at the door to take a code, so the only one who could type it was the seller
// (who would then mark their own delivery done with the buyer's code). The buyer confirms instead.
const PROOF: Record<Kind, Proof> = {
  MEETUP: 'CODE', RIDER: 'CODE',
  COURIER_BOOKED: 'COURIER_RECORD',
  COURIER_PRACTICE: 'BUYER_ONLY', OWN_WAYBILL: 'BUYER_ONLY', BUS: 'BUYER_ONLY', UNKNOWN: 'BUYER_ONLY',
};
export const proofOf = (k: Kind): Proof => PROOF[k];
/** A handover code exists only where a person (the seller at a meetup, or the rider) types it at the handover. */
export const usesHandoverCode = (k: Kind) => PROOF[k] === 'CODE';

const MOVING = ['BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY'] as const;
const ON_THE_WAY = ['PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY'] as const;

/** Which status may follow which, per kind. Statuses only move forward; CONFIRMED is the buyer's (or their trusted person's) word. */
const MOVES: Record<Kind, Partial<Record<Status, readonly Status[]>>> = {
  RIDER: {
    CREATED: ['BOOKED', 'CANCELLED', 'CONFIRMED'],
    BOOKED: ['PICKED_UP', 'DELIVERED', 'CANCELLED', 'CONFIRMED'],
    PICKED_UP: ['IN_TRANSIT', 'OUT_FOR_DELIVERY', 'DELIVERED', 'CONFIRMED', 'RETURNING'],
    IN_TRANSIT: ['OUT_FOR_DELIVERY', 'DELIVERED', 'CONFIRMED', 'RETURNING'],
    OUT_FOR_DELIVERY: ['DELIVERED', 'CONFIRMED', 'RETURNING'],
    DELIVERED: ['CONFIRMED'],
    // The rider couldn't deliver (buyer unreachable, refused, wrong address, item problem). If the buyer calls back in
    // time the rider goes again; otherwise the parcel goes back and the seller says when they have it.
    RETURNING: ['OUT_FOR_DELIVERY', 'RETURNED'],
  },
  COURIER_BOOKED: {
    BOOKED: ['PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY', 'DELIVERED', 'FAILED', 'CANCELLED', 'CONFIRMED'],
    PICKED_UP: ['IN_TRANSIT', 'OUT_FOR_DELIVERY', 'DELIVERED', 'FAILED', 'CANCELLED', 'CONFIRMED'],
    IN_TRANSIT: ['OUT_FOR_DELIVERY', 'DELIVERED', 'FAILED', 'CANCELLED', 'CONFIRMED'],
    OUT_FOR_DELIVERY: ['DELIVERED', 'FAILED', 'CANCELLED', 'CONFIRMED'],
    // The courier can still report a failed or returned delivery after a "delivered" scan, until the money is released.
    DELIVERED: ['CONFIRMED', 'FAILED', 'CANCELLED'],
  },
  COURIER_PRACTICE: {
    BOOKED: ['PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY', 'DELIVERED', 'FAILED', 'CANCELLED', 'CONFIRMED'],
    PICKED_UP: ['IN_TRANSIT', 'OUT_FOR_DELIVERY', 'DELIVERED', 'FAILED', 'CONFIRMED'],
    IN_TRANSIT: ['OUT_FOR_DELIVERY', 'DELIVERED', 'FAILED', 'CONFIRMED'],
    OUT_FOR_DELIVERY: ['DELIVERED', 'FAILED', 'CONFIRMED'],
    DELIVERED: ['CONFIRMED'],
  },
  OWN_WAYBILL: { IN_TRANSIT: ['CONFIRMED'] },
  BUS: { IN_TRANSIT: ['AT_PARK', 'CANCELLED', 'CONFIRMED'], AT_PARK: ['CONFIRMED'] },
  MEETUP: { BOOKED: ['DELIVERED', 'CANCELLED', 'CONFIRMED'], DELIVERED: ['CONFIRMED'] },
  UNKNOWN: {},
};
/** Deliveries recorded before "report a problem" stopped changing the status keep this way out. */
const LEGACY_ISSUE: readonly Status[] = ['CONFIRMED'];

export function canMove(kind: Kind, from: string, to: string): boolean {
  if (from === 'ISSUE') return kind !== 'UNKNOWN' && LEGACY_ISSUE.includes(to as Status);
  return (MOVES[kind][from as Status] ?? []).includes(to as Status);
}

/** Statuses in which a delivery is still open: shown, and the agreement points at it. */
export const ACTIVE_STATUSES: readonly Status[] = ['CREATED', 'BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'AT_PARK', 'OUT_FOR_DELIVERY', 'DELIVERED', 'ISSUE', 'RETURNING'];
export const isActive = (s: any) => !!s && ACTIVE_STATUSES.includes(s.status);

type Rule = { roles: readonly Role[]; kinds: Partial<Record<Kind, readonly string[]>>; allowedInDispute?: true };

const ALL_OPEN = [...ACTIVE_STATUSES];
/**
 * Actions on an existing delivery: who may take them, for which kinds, in which statuses. Extra conditions that are
 * about people rather than the delivery (who ordered a rider, whether a rider's fee is paid) are applied in refusalFor.
 */
export const SHIPMENT_ACTIONS: Record<string, Rule> = {
  get: { roles: ['SELLER', 'BUYER', 'STAFF'], kinds: Object.fromEntries(KINDS.map(k => [k, ['*']])) as any, allowedInDispute: true },
  reportIssue: { roles: ['SELLER', 'BUYER'], kinds: Object.fromEntries(KINDS.map(k => [k, ALL_OPEN])) as any, allowedInDispute: true },
  extendInspection: { roles: ['BUYER'], kinds: { RIDER: ['DELIVERED'], COURIER_PRACTICE: ['DELIVERED'], COURIER_BOOKED: ['DELIVERED'] } },
  shareRiderLink: { roles: ['SELLER', 'BUYER', 'STAFF'], kinds: { RIDER: ['CREATED', ...MOVING] } },
  callRider: { roles: ['SELLER', 'STAFF'], kinds: { RIDER: MOVING } },
  // "This is not my rider": the person collecting is not the rider on the job. Only before pickup (shared/wrong-rider.ts).
  notMyRider: { roles: ['SELLER', 'STAFF'], kinds: { RIDER: ['CREATED', 'BOOKED'] } },
  // Where the rider collects: added or corrected by the seller until the parcel is picked up.
  setRiderPickup: { roles: ['SELLER', 'STAFF'], kinds: { RIDER: ['CREATED', 'BOOKED'] } },
  setRiderDropoff: { roles: ['SELLER', 'STAFF'], kinds: { RIDER: ['CREATED', 'BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY', 'ISSUE'] } },
  markPickedUp: { roles: ['SELLER', 'STAFF'], kinds: { RIDER: ['BOOKED'] } },
  // The parcel a rider couldn't deliver is back with the seller.
  itemReturned: { roles: ['SELLER', 'STAFF'], kinds: { RIDER: ['RETURNING'] } },
  // The buyer changes the address: once before the first try, or after a failed try (shared/rider-new-address.ts).
  newAddress: { roles: ['BUYER'], kinds: { RIDER: ['BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY', 'RETURNING'] } },
  // At a meetup the seller types the buyer's code. A rider enters it through the rider link, never the seller's app.
  confirmCode: { roles: ['SELLER', 'STAFF'], kinds: { MEETUP: ['BOOKED'] } },
  resendCode: { roles: ['BUYER'], kinds: { MEETUP: ['BOOKED'], RIDER: ['CREATED', ...MOVING] } },
  busArrived: { roles: ['BUYER'], kinds: { BUS: ['IN_TRANSIT'] } },
  setMeetup: { roles: ['BUYER'], kinds: { MEETUP: ['BOOKED'] } },
  meetupCheckin: { roles: ['SELLER', 'BUYER', 'STAFF'], kinds: { MEETUP: ['BOOKED'] } },
  meetupLate: { roles: ['SELLER', 'BUYER', 'STAFF'], kinds: { MEETUP: ['BOOKED'] } },
  meetupChecklist: { roles: ['BUYER'], kinds: { MEETUP: ['BOOKED'] } },
  // The seller suggests another time or place; the buyer accepts by setting it.
  proposeMeetupChange: { roles: ['SELLER'], kinds: { MEETUP: ['BOOKED'] } },
  // The other person didn't come; or someone feels unsafe and leaves (no penalty, the money stays held).
  meetupNoShow: { roles: ['SELLER', 'BUYER'], kinds: { MEETUP: ['BOOKED'] } },
  meetupLeave: { roles: ['SELLER', 'BUYER'], kinds: { MEETUP: ['BOOKED'] } },
  // A courier booked through Cleer can't be cancelled from the app: the seller asks Cleer to do it.
  askCancelCourier: { roles: ['SELLER'], kinds: { COURIER_BOOKED: ['BOOKED'] } },
  // Testing only: the practice courier moves on by itself every few minutes; either side can also move it one step now,
  // so a whole delivery can be walked through without waiting. No real courier has this.
  practiceStep: { roles: ['SELLER', 'BUYER'], kinds: { COURIER_PRACTICE: MOVING } },
  // Only once the parcel is on its way: "not arrived" minutes after booking just worries the seller.
  notArrived: { roles: ['BUYER'], kinds: { RIDER: ON_THE_WAY, COURIER_BOOKED: ON_THE_WAY, COURIER_PRACTICE: ON_THE_WAY, BUS: ['IN_TRANSIT'], OWN_WAYBILL: ['IN_TRANSIT'] } },
  buyerConfirm: { roles: ['BUYER'], kinds: {
    RIDER: ['CREATED', ...MOVING, 'DELIVERED', 'ISSUE'], COURIER_BOOKED: [...MOVING, 'DELIVERED', 'ISSUE'], COURIER_PRACTICE: [...MOVING, 'DELIVERED', 'ISSUE'],
    OWN_WAYBILL: ['IN_TRANSIT', 'ISSUE'], BUS: ['IN_TRANSIT', 'AT_PARK', 'ISSUE'],
    // A meetup code releases the money at once, so there is nothing left for the buyer to confirm after it.
    MEETUP: ['BOOKED', 'ISSUE'],
  } },
  // "What arrived?": accept some of the items, wherever the buyer could accept them all (buyerConfirm). Runs in
  // client-write with the release PIN (shared/door-outcome.ts); listed here so the gate and the app's buttons agree.
  // Whether the deal has an item list is checked by the action and told to the app as `partOffer`.
  acceptPart: { roles: ['BUYER'], kinds: {
    RIDER: ['CREATED', ...MOVING, 'DELIVERED', 'ISSUE'], COURIER_BOOKED: [...MOVING, 'DELIVERED', 'ISSUE'], COURIER_PRACTICE: [...MOVING, 'DELIVERED', 'ISSUE'],
    OWN_WAYBILL: ['IN_TRANSIT', 'ISSUE'], BUS: ['IN_TRANSIT', 'AT_PARK', 'ISSUE'], MEETUP: ['BOOKED', 'ISSUE'],
  } },
  // The buyer refuses the parcel at the door, with a reason (shared/door-outcome.ts). Only a rider, who carries it
  // back: a courier's return is arranged by Cleer through "report a problem".
  refuseParcel: { roles: ['BUYER'], kinds: { RIDER: ON_THE_WAY } },
  // Only before the parcel leaves. After that the courier, rider or bus has it: report a problem instead.
  cancel: { roles: ['SELLER', 'BUYER'], kinds: { RIDER: ['CREATED', 'BOOKED'], COURIER_BOOKED: ['BOOKED'], COURIER_PRACTICE: ['BOOKED'], MEETUP: ['BOOKED'] } },
};

/** Actions that start a delivery. They need no open delivery (setMeetup and a rider-fee retry may also update their own). */
export const START_ACTIONS: Record<string, { roles: readonly Role[]; startsDelivery: boolean }> = {
  quotes: { roles: ['SELLER', 'STAFF'], startsDelivery: false },
  paidCourierOptions: { roles: ['SELLER', 'STAFF'], startsDelivery: false },
  requestTopUp: { roles: ['SELLER'], startsDelivery: true },
  declineTopUp: { roles: ['BUYER'], startsDelivery: false },
  // After paying and before anything is booked, the buyer changes the address once (shared/paid-address-change.ts).
  changeAddress: { roles: ['BUYER'], startsDelivery: false },
  requestSellerPayment: { roles: ['SELLER'], startsDelivery: true },
  bookCourier: { roles: ['SELLER', 'STAFF'], startsDelivery: true },
  assignRider: { roles: ['SELLER', 'BUYER', 'STAFF'], startsDelivery: true },
  registerBus: { roles: ['SELLER', 'STAFF'], startsDelivery: true },
  attachDomesticTracking: { roles: ['SELLER', 'STAFF'], startsDelivery: true },
  attachInternationalTracking: { roles: ['SELLER', 'STAFF'], startsDelivery: true },
  // "Booked already" with the seller's own courier: the buyer's address before the waybill exists. Not a delivery itself,
  // but allowed exactly when one could be started (paid, not delivered, nothing under way), so never while a Cleer
  // courier or the buyer's rider has it.
  ownCourierAddress: { roles: ['SELLER', 'STAFF'], startsDelivery: true },
  setMeetup: { roles: ['BUYER'], startsDelivery: true },
};

/** Actions that work before the deal is paid and have their own checks (no delivery exists yet). */
export const PRE_DEAL_ACTIONS = new Set(['prequote', 'selectQuote', 'setPickup', 'myPickup', 'confirmParcel', 'sellerQuotes', 'sellerChooseDelivery', 'setDropoff', 'deliveryEstimate', 'myRiders', 'myDropoff', 'priceCheck']);

/** Every action delivery-action knows, so a new one without rules fails the tests. */
/** Checked in refusalFor and by the action itself: a return belongs to the dispute (shared/return-shipping.ts). */
export const DISPUTE_ACTIONS = ['bookReturn'] as const;
/** Deal chat's call button: buyer and seller only, with its own checks (shared/deal-call.ts). */
export const CALL_ACTIONS = ['callCheck', 'callOther'] as const;
/** Pay on delivery by QR (shared/door-pay.ts): before payment, buyer and seller only; door-pay.ts checks the rest. */
export const DOOR_PAY_ACTIONS = ['doorPayStatus', 'doorPayChoose', 'doorPayRiderLink'] as const;
export const ALL_ACTIONS = new Set([...Object.keys(SHIPMENT_ACTIONS), ...Object.keys(START_ACTIONS), ...PRE_DEAL_ACTIONS, ...DISPUTE_ACTIONS, ...CALL_ACTIONS, ...DOOR_PAY_ACTIONS]);

const ROLE_SENTENCE: Record<Role, string> = { SELLER: 'Only the seller can do this.', BUYER: 'Only the buyer can do this.', STAFF: 'Only the shop owner can do this.' };
const PAYABLE = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'DISPUTED'];

export type GateInput = {
  action: string;
  role: Role;
  /** The caller's own user id; with staff it is the owner they act for. */
  actor: string;
  agreement: any;
  shipment: any | null;
  /** The staff member's allowed actions, when role is STAFF. */
  staffActions?: ReadonlySet<string>;
};
export type Refusal = { code: string; message: string };

/**
 * Why an action is refused for this caller, or null when it is allowed. Refusals use the codes the app already
 * knows, checked in a fixed order: agreement, role, delivery present, kind, status, then who ordered a rider.
 */
export function refusalFor(i: GateInput): Refusal | null {
  const { action, role, agreement: a, shipment } = i;
  if (action === 'get') return null;
  if (role === 'STAFF' && !i.staffActions?.has(action)) return { code: 'FORBIDDEN', message: ROLE_SENTENCE.STAFF };
  // A return (Edge-Del-Return) belongs to the dispute, not to the deal's own delivery: the action checks the rest.
  if (action === 'bookReturn') return a.status === 'DISPUTED' ? null : { code: 'NOT_AVAILABLE', message: 'There is no return to book on this case.' };
  if (!PAYABLE.includes(a.status)) return { code: 'NOT_FUNDED', message: 'Delivery starts after the buyer pays.' };
  const shipmentRule = SHIPMENT_ACTIONS[action];
  if (a.status === 'DISPUTED' && !shipmentRule?.allowedInDispute) return { code: 'DISPUTED', message: 'This agreement is in dispute.' };
  if (!shipment && a.activeShipmentId) return { code: 'BOOKING_PENDING', message: 'A delivery booking is pending review. Contact support before booking again.' };
  const open = isActive(shipment);

  const start = START_ACTIONS[action];
  // A starter, unless it is setMeetup on the buyer's own open meetup (then it is an update, checked below).
  if (start && !(action === 'setMeetup' && open && kindOf(shipment) === 'MEETUP')) {
    if (!start.roles.includes(role)) return { code: 'FORBIDDEN', message: ROLE_SENTENCE[start.roles[0]] };
    if (action === 'changeAddress') {
      if (!['FUNDED', 'IN_PROGRESS'].includes(a.status)) return { code: 'TOO_LATE', message: 'The address can’t be changed on this order now.' };
      if (!a.deliveryDropoff || a.goodsDestination === 'shippedAbroad') return { code: 'NOT_AVAILABLE', message: 'Message the seller to change where this goes.' };
      // Once a rider has the job or a courier is booked, the change goes through the delivery itself (newAddress).
      if (open && !(kindOf(shipment) === 'RIDER' && shipment.status === 'CREATED' && !shipment.riderAcceptedAt)) return { code: 'USE_NEW_ADDRESS', message: 'Your delivery is already booked. Change the address on the delivery.' };
    }
    if (start.startsDelivery) {
      // A staged deal is paid stage by stage, each approved by the buyer. A delivery hands over the whole item and its
      // handover moves the whole deal to release, which would pay every stage the buyer never approved.
      if (a.disbursementType === 'MILESTONES') return { code: 'NOT_FOR_STAGES', message: 'This deal is paid in stages. Release each stage from the deal page.' };
      // A new delivery is only for a paid deal that has not been delivered yet.
      if (!['FUNDED', 'IN_PROGRESS'].includes(a.status)) return { code: 'TOO_LATE', message: 'This order has already been delivered.' };
      // assignRider may complete its own unpaid-fee rider (a retry after a timeout); the action checks it is the same one.
      const retry = action === 'assignRider' && open && kindOf(shipment) === 'RIDER' && shipment.status === 'CREATED';
      if (open && !retry) return { code: 'SHIPMENT_EXISTS', message: 'Cancel the current delivery first.' };
    }
    return null;
  }
  if (!shipmentRule) return { code: 'UNKNOWN_ACTION', message: 'This step is not available.' };
  if (!shipmentRule.roles.includes(role)) return { code: 'FORBIDDEN', message: ROLE_SENTENCE[shipmentRule.roles.includes('SELLER') ? 'SELLER' : 'BUYER'] };
  if (!open) return { code: 'NO_SHIPMENT', message: 'There is no delivery in progress.' };
  const kind = kindOf(shipment);
  const statuses = shipmentRule.kinds[kind];
  // A parcel on a bus is already with the park: say so, rather than "not available".
  if (action === 'cancel' && kind === 'BUS') return { code: 'MUST_DISPUTE', message: 'The bus park already has the parcel, so the delivery can no longer be cancelled. Report a problem instead.' };
  if (!statuses) return notForKind(action, kind);
  if (!statuses.includes('*') && !statuses.includes(shipment.status)) return wrongStatus(action, kind, shipment.status);
  // People rules.
  if (action === 'cancel') {
    if (kind === 'RIDER') {
      // A rider paid through Cleer is cancelled by whoever ordered and pays them; a rider paid directly, by the seller.
      const orderer = shipment.riderFeeAgreementId ? shipment.orderedById : a.recipientId;
      if (orderer !== i.actor) return { code: 'FORBIDDEN', message: 'Only the person who ordered this rider can cancel it.' };
    } else if (kind !== 'MEETUP' && role !== 'SELLER') return { code: 'FORBIDDEN', message: ROLE_SENTENCE.SELLER };
    if (kind === 'COURIER_BOOKED' && !CANCEL_REFUND_VERIFIED.has(shipment.provider)) {
      return { code: 'COURIER_CANCEL_UNAVAILABLE', message: 'This courier booking cannot be cancelled in the app yet. Report a problem and Cleer will close it with the courier.' };
    }
  }
  if (action === 'shareRiderLink' && (shipment.orderedById ?? a.recipientId) !== i.actor) return { code: 'FORBIDDEN', message: 'Only the person who ordered this rider can share their link.' };
  return null;
}

function notForKind(action: string, kind: Kind): Refusal {
  if (kind === 'OWN_WAYBILL' && ['confirmCode', 'resendCode', 'markPickedUp', 'cancel'].includes(action)) {
    return { code: 'EXTERNAL_SHIPMENT', message: 'The courier is handling this parcel. Report a problem in Cleer if the delivery details need to change.' };
  }
  if (['confirmCode', 'resendCode'].includes(action)) {
    if (kind === 'COURIER_PRACTICE') return { code: 'NO_HANDOVER_CODE', message: 'This test delivery has no delivery code. When it arrives, the buyer checks it and confirms in Cleer.' };
    if (kind === 'COURIER_BOOKED') return { code: 'NO_HANDOVER_CODE', message: 'The courier confirms this delivery itself, so there is no delivery code. When it arrives, the buyer checks it and confirms in Cleer.' };
    if (kind === 'BUS') return { code: 'NO_HANDOVER_CODE', message: 'Bus parcels have no delivery code. The buyer checks the parcel at the park and confirms in Cleer.' };
  }
  if (['meetupCheckin', 'meetupLate', 'meetupChecklist', 'setMeetup'].includes(action)) return { code: 'NOT_MEETUP', message: 'This is only for meetups.' };
  if (['callRider', 'shareRiderLink'].includes(action)) return { code: 'FORBIDDEN', message: 'This delivery has no rider.' };
  if (action === 'markPickedUp' && (kind === 'COURIER_BOOKED' || kind === 'COURIER_PRACTICE')) return { code: 'COURIER_HANDLES', message: 'The courier records pickup itself.' };
  if (action === 'busArrived') return { code: 'NOT_BUS', message: 'This is only for parcels sent by bus.' };
  return { code: 'NOT_AVAILABLE', message: 'This step is not available for this delivery.' };
}

function wrongStatus(action: string, kind: Kind, status: string): Refusal {
  const done = ['DELIVERED', 'CONFIRMED'].includes(status);
  if (action === 'cancel') {
    if (done) return { code: 'TOO_LATE', message: 'This delivery has already been recorded.' };
    const who = kind === 'RIDER' ? 'The rider' : kind === 'BUS' ? 'The bus park' : 'The courier';
    return { code: 'MUST_DISPUTE', message: `${who} already has the parcel, so it can no longer be cancelled. Report a problem instead.` };
  }
  if (done && ['confirmCode', 'resendCode', 'notArrived', 'buyerConfirm', 'acceptPart', 'refuseParcel', 'setMeetup', 'markPickedUp', 'busArrived'].includes(action)) {
    return { code: action === 'setMeetup' ? 'TOO_LATE' : 'ALREADY_DELIVERED', message: action === 'setMeetup' ? 'This handover has already been recorded.' : 'This delivery has already been recorded.' };
  }
  return { code: 'WRONG_STATUS', message: 'This step is not available at this stage. Refresh to see the current status.' };
}

/** Every step this caller may take now, for the app to draw its buttons from. Looking ('get') is always allowed and not listed. */
export function allowedActions(i: Omit<GateInput, 'action'>): string[] {
  const names = new Set([...Object.keys(SHIPMENT_ACTIONS), ...Object.keys(START_ACTIONS)].filter(n => n !== 'get'));
  return [...names].filter(action => !refusalFor({ ...i, action })).sort();
}

const COURIER_NAMES: Record<string, string> = { fez: 'Fez Delivery', shipbubble: 'Shipbubble', dellyman: 'Dellyman', mock: 'Practice courier' };
/** The courier's name for people: never an internal id like "fez" or "mock". A seller-typed carrier is shown as typed. */
export function courierName(s: any): string | null {
  if (!s || s.method !== 'COURIER') return null;
  const kind = kindOf(s);
  if (kind === 'OWN_WAYBILL') return typeof s.provider === 'string' && s.provider.trim() ? s.provider.trim() : 'Courier';
  return COURIER_NAMES[s.provider] ?? 'Courier';
}

/**
 * The only way to change a delivery's status. Refuses a change the table does not list for this kind, and writes only
 * if the status is still the one that was read, so a late or duplicate update cannot overwrite a newer one.
 * Throws CHANGED in both cases; callers that must not fail (courier sync) check canMove first.
 */
export async function moveShipment(client: any, shipment: any, to: Status, fields: Record<string, unknown> = {}, condition: Record<string, unknown> = {}) {
  if (!canMove(kindOf(shipment), shipment.status, to)) throw Object.assign(new Error('CHANGED|This delivery changed. Refresh to see its current status.'), { name: 'CHANGED' });
  // A rider paid from the buyer's delivery money: that money is set aside as the parcel is collected, on every way a
  // pickup can be recorded (seller's app, rider's page, USSD). No money, no pickup.
  if (['PICKED_UP', 'OUT_FOR_DELIVERY', 'DELIVERED', 'CONFIRMED'].includes(to) && shipment.riderFeeAgreementId) await claimHeldDelivery(client, shipment);
  const result = await client.graphql({
    query: 'mutation MoveShipment($input: UpdateShipmentInput!, $condition: ModelShipmentConditionInput) { updateShipment(input: $input, condition: $condition) { id status agreementId participants updatedAt } }',
    variables: { input: { id: shipment.id, status: to, ...fields }, condition: { status: { eq: shipment.status }, ...condition } },
  });
  if (result.errors?.length || !result.data?.updateShipment) throw Object.assign(new Error('CHANGED|This delivery changed. Refresh to see its current status.'), { name: 'CHANGED' });
  return result.data.updateShipment;
}

/**
 * For cancelling the whole deal: whether something is under way that a plain cancel would leave behind (a booked
 * courier or rider, a parcel on a bus, the seller's own courier). A meetup that is only arranged is not.
 */
export function deliveryUnderWay(s: any): boolean {
  if (!isActive(s)) return false;
  if (kindOf(s) === 'MEETUP') return s.status !== 'BOOKED';
  return s.status !== 'CREATED';
}

/**
 * Whether the seller of this deal may offer courier delivery from their own pickup address (the buyer then sees a
 * price and adds it before paying). One rule for the deal page and for saving the pickup, so the app never shows a
 * button the server refuses. A parcel going abroad is priced differently: the buyer gives the address abroad first
 * and the seller adds the DHL, UPS or FedEx price to it.
 */
export function courierOfferRefusal(a: any): { code: string; message: string } | null {
  if (!['AWAITING_RECIPIENT', 'AWAITING_FUNDING'].includes(a?.status ?? '')) return { code: 'TOO_LATE', message: 'Courier delivery can only be offered before the buyer pays.' };
  if (a.storefrontListingId) return { code: 'USE_SHOP_PICKUP', message: 'This is a shop order. Set the pickup address in your shop details.' };
  if (a.disbursementType !== 'ONE_TIME' || a.currency !== 'NGN' || a.serviceKind || String(a.category ?? '').toLowerCase() !== 'physical_goods') {
    return { code: 'COURIER_NOT_OFFERED', message: 'Courier delivery is for one-off sales of physical goods.' };
  }
  if (a.goodsDestination === 'shippedAbroad') {
    return { code: 'ABROAD_PRICED_AFTER_ADDRESS', message: 'This parcel is going abroad. Once the buyer adds their address, you add the shipping price.' };
  }
  if (a.deliveryFeeState) return { code: 'QUOTE_CHOSEN', message: 'The buyer already chose a courier price from your address. Ask them to remove it first.' };
  return null;
}
