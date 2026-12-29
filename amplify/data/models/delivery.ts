import { a } from "@aws-amplify/backend";

/**
 * Delivery without Cleer riders. One active Shipment per agreement; every step appends a DeliveryEvent.
 * Events form a hash chain (prevHash → hash) so proof can't be edited after the fact.
 * Clients READ only; all writes go through delivery-action / courier-webhook / rider-gateway.
 */
export const Place = a.customType({
  name: a.string().required(),
  address: a.string(),
  state: a.string(),
  lat: a.float(),
  lng: a.float(),
  kind: a.string(), // MALL | BANK | POLICE | FUEL | PARK | OTHER
});

/** Buyer's 6-digit code, keyed and hashed, in a table no participant can read. The seller enters it at handover. */
export const HandoverCode = a.model({
  id: a.id().required(), // the shipment id (the rider pickup code's row: `<shipment id>:pickup`; a buyer's new address: `<shipment id>:newaddr`)
  hash: a.string().required(),
  /** The code sealed with the server's key (shared/handover-code.ts), so the same code can be shown again. Never sent as-is. */
  sealed: a.string(),
  attempts: a.integer(),
  expiresAt: a.datetime(),
  lockedUntil: a.datetime(),
}).identifier(['id']).authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

/** Hashed, short-lived bearer links sent only to the assigned rider. */
export const RiderAccess = a.model({
  id: a.id().required(), shipmentId: a.id().required(), phone: a.phone().required(),
  verificationAttempts: a.integer(),
  expiresAt: a.datetime().required(), lastLocationAt: a.datetime(),
}).identifier(['id']).authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

export const Shipment = a.model({
  agreementId: a.id().required(),
  agreement: a.belongsTo('Agreement', 'agreementId'),
  sellerId: a.id().required(),
  buyerId: a.id().required(),
  method: a.enum(['COURIER', 'RIDER', 'BUS', 'MEETUP']),
  // RETURNING: a rider couldn't deliver and is taking it back; RETURNED: the seller has it back.
  status: a.enum(['CREATED', 'BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'AT_PARK', 'OUT_FOR_DELIVERY', 'DELIVERED', 'CONFIRMED', 'ISSUE', 'FAILED', 'CANCELLED', 'RETURNING', 'RETURNED']),

  /** MEETUP | RIDER | COURIER_BOOKED | COURIER_PRACTICE | OWN_WAYBILL | BUS: decides what this delivery supports (functions/shared/delivery-rules.ts). */
  kind: a.string(),
  /** Set when someone reports a problem. The status keeps following the delivery, so courier and rider updates still arrive. */
  issueOpenAt: a.datetime(),
  /** When Cleer last asked the courier about this parcel. Polling takes the longest-waiting first, so none is starved. */
  lastPolledAt: a.datetime(),
  /** A failed courier parcel the courier reported back with the seller. Tracking stops then; money moves only by staff. */
  returnedAt: a.datetime(),
  /** A return booked through Cleer (buyer → seller) for this dispute; it never moves the deal's own delivery. */
  returnForDisputeId: a.id(),
  orderedById: a.id(),
  riderUserId: a.id(),
  riderFeeAgreementId: a.id(),
  riderFeeAmount: a.float(),
  // COURIER
  provider: a.string(),
  providerRef: a.string(),
  trackingUrl: a.string(),
  externalTracking: a.boolean(),
  destinationCountry: a.string(),
  quotedPrice: a.float(),
  /** What paid for this courier booking, in naira: the buyer's delivery fee, their extra payment, the seller's payment. A cancel gives back exactly these. */
  paidFromHeld: a.float(),
  paidFromTopUp: a.float(),
  paidFromSeller: a.float(),
  // RIDER (basic phone)
  riderName: a.string(),
  riderPhone: a.phone(),
  riderRef: a.string(),         // 6-char ref the rider types into USSD/SMS
  riderPhoneType: a.string(),
  riderLang: a.string(),
  busCollectorName: a.string(),  // the name the parcel is waybilled to: who may collect it at the park
  busExpectedAt: a.datetime(),   // when the seller expects it at the park (for the late-bus check)        // en | pcm | yo | ha | ig: the language of the rider's texts and page   // SMART | BASIC | VOICE: how the rider gets instructions
  // BUS
  busCompany: a.string(),
  originPark: a.string(),
  destinationPark: a.string(),
  waybillNumber: a.string(),
  packingVideoKey: a.string(),  // optional, best practice — strengthens seller against late claims
  busPlate: a.string(),
  busDriverPhone: a.string(),
  busAgentPhone: a.string(),
  // MEETUP
  meetupPlace: a.ref('Place'),
  meetupAt: a.datetime(),
  meetupWaitMinutes: a.integer(),
  meetupFlexible: a.boolean(),

  pickup: a.ref('Place'),
  dropoff: a.ref('Place'),
  handoverCodeHash: a.string(), // only on shipments from before HandoverCode
  handoverCodeExpiresAt: a.datetime(),
  /** Rider pickup: HMAC-style salted hash of the seller's 4-digit code, keyed with HANDOVER_CODE_KEY (same as handoverCodeHash). Useless without the key. */
  pickupCodeHash: a.string(),
  /** Set when the rider accepts the job on the rider link, and when they tell us they are at pickup. */
  riderAcceptedAt: a.datetime(),
  // The rider tapped "Not for me" before accepting (rider page or WhatsApp). The seller picks another rider.
  riderDeclinedAt: a.datetime(),
  riderArrivedPickupAt: a.datetime(),
  eta: a.datetime(),
  lastLat: a.float(),
  lastLng: a.float(),
  lastLocationAt: a.datetime(),
  lastEventHash: a.string(),
  deliveredAt: a.datetime(),
  confirmedAt: a.datetime(),
  participants: a.string().array(),
  events: a.hasMany('DeliveryEvent', 'shipmentId'),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("agreementId").sortKeys(["createdAt"]).queryField("shipmentsByAgreement"),
  index("riderPhone").queryField("shipmentsByRiderPhone"),
  index("riderRef").queryField("shipmentsByRiderRef"),
  index("providerRef").queryField("shipmentsByProviderRef"),
  index("status").sortKeys(["createdAt"]).queryField("shipmentsByStatus"),
]).authorization(allow => [
  allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']),
]);

export const DeliveryEvent = a.model({
  shipmentId: a.id().required(),
  shipment: a.belongsTo('Shipment', 'shipmentId'),
  agreementId: a.id().required(),
  type: a.enum(['BOOKED', 'RIDER_ASSIGNED', 'PICKED_UP', 'LOCATION', 'LOADED', 'DEPARTED', 'AT_PARK', 'OUT_FOR_DELIVERY', 'DELIVERED', 'CODE_CONFIRMED', 'BUYER_CONFIRMED', 'PACKING_PHOTO', 'PACKING_VIDEO', 'WAYBILL', 'HANDOVER_PHOTO', 'MEETUP_SET', 'MEETUP_CHECKIN', 'MEETUP_CHECKLIST', 'ISSUE', 'FAILED', 'CANCELLED', 'ADMIN_NOTE', 'RIDER_PHOTO', 'MEETUP_LATE', 'NOT_ARRIVED',
    // Rider at the buyer's gate; a rider couldn't deliver; the parcel is back with the seller; meetup changes.
    'AT_DOOR', 'NOT_DELIVERED', 'RETURNED', 'NO_SHOW', 'MEETUP_PROPOSED', 'MEETUP_LEFT',
    // A rider's job before pickup (RWA-Everyone): accepted, fee held by Cleer, at the seller's.
    'RIDER_ACCEPTED', 'RIDER_FEE_SECURED', 'RIDER_AT_PICKUP']),
  source: a.enum(['COURIER_API', 'RIDER_USSD', 'RIDER_SMS', 'RIDER_VOICE', 'RIDER_WEB', 'RIDER_WHATSAPP', 'SELLER_APP', 'BUYER_APP', 'PARK_OFFICE', 'TRUSTED_PERSON', 'SYSTEM', 'ADMIN']),
  actorId: a.string(),
  note: a.string(),
  mediaKeys: a.string().array(),
  lat: a.float(),
  lng: a.float(),
  accuracyM: a.float(),
  occurredAt: a.datetime().required(),
  prevHash: a.string(),
  hash: a.string().required(),
  participants: a.string().array(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("shipmentId").sortKeys(["occurredAt"]).queryField("deliveryEventsByShipment"),
  index("agreementId").sortKeys(["occurredAt"]).queryField("deliveryEventsByAgreement"),
]).authorization(allow => [
  allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']),
]);

export const CourierQuote = a.customType({
  provider: a.string().required(),
  serviceName: a.string().required(),
  price: a.float().required(),
  etaHours: a.float(),
  quoteId: a.string().required(),
  expiresAt: a.datetime(),
});

/**
 * Pay on delivery by QR (functions/shared/door-pay.ts): the buyer of an unpaid deal chose to pay at the door. Keyed by
 * the deal id, kept off Agreement. Written only by delivery-action; read by delivery-action and public-lookup (the
 * rider's page). The rider link's token is never stored, only its SHA-256. Nobody reads the row directly: the buyer
 * and seller get what they need through deliveryAction doorPayStatus.
 */
export const DoorPay = a.model({
  id: a.id().required(),              // the agreement id
  status: a.enum(['ON', 'OFF']),
  buyerId: a.id(),
  sellerId: a.id(),
  chosenAt: a.datetime(),
  riderTokenHash: a.string(),
  riderLinkAt: a.datetime(),
  riderLinkExpiresAt: a.datetime(),
}).identifier(['id']).authorization(allow => [allow.groups(['ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

/**
 * A notice the team posts for every customer while something outside Cleer is slow (bank transfers, payouts, SMS
 * codes, couriers). Shown in the app until it ends; it always ends by itself (functions/shared/service-notice.ts).
 * Only staff actions write it; customers read it through the app's own call, never directly.
 */
export const ServiceNotice = a.model({
  kind: a.string().required(),        // PAYMENTS | PAYOUTS | CODES | DELIVERY | GENERAL
  title: a.string().required(),
  body: a.string().required(),
  startsAt: a.datetime().required(),
  endsAt: a.datetime().required(),
  endedAt: a.datetime(),              // set when staff end it early
  createdById: a.id(),
  endedById: a.id(),
  createdAt: a.datetime(),
}).authorization(allow => [allow.authenticated().to(['read'])]).disableOperations(['subscriptions']);

/** A day couriers are not moving (holiday, sit-at-home, election, curfew, strike). Delivery deadlines pause on it. */
export const NonDeliveryDay = a.model({
  date: a.date().required(),          // the Lagos calendar day
  state: a.string().required(),       // '*' for the whole country, or one state's name
  reason: a.string(),
  createdById: a.id(),
  createdAt: a.datetime(),
}).authorization(allow => [allow.authenticated().to(['read'])]).disableOperations(['subscriptions']);
