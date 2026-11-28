import { a } from "@aws-amplify/backend";

/**
 * Delivery without Cleer riders. One active Shipment per agreement; every step appends a DeliveryEvent.
 * Events form a hash chain (prevHash → hash) so proof can't be edited after the fact.
 * Clients READ only; all writes go through delivery-action / courier-webhook / rider-gateway.
 */
export const Place = a.customType({
  name: a.string().required(),
  address: a.string(),
  lat: a.float(),
  lng: a.float(),
  kind: a.string(), // MALL | BANK | POLICE | FUEL | PARK | OTHER
});

/** Buyer's 6-digit code, keyed and hashed, in a table no participant can read. The seller enters it at handover. */
export const HandoverCode = a.model({
  id: a.id().required(), // the shipment id
  hash: a.string().required(),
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
  status: a.enum(['CREATED', 'BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'AT_PARK', 'OUT_FOR_DELIVERY', 'DELIVERED', 'CONFIRMED', 'ISSUE', 'FAILED', 'CANCELLED']),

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
  // RIDER (basic phone)
  riderName: a.string(),
  riderPhone: a.phone(),
  riderRef: a.string(),         // 6-char ref the rider types into USSD/SMS
  riderPhoneType: a.string(),   // SMART | BASIC | VOICE: how the rider gets instructions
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
  type: a.enum(['BOOKED', 'RIDER_ASSIGNED', 'PICKED_UP', 'LOCATION', 'LOADED', 'DEPARTED', 'AT_PARK', 'OUT_FOR_DELIVERY', 'DELIVERED', 'CODE_CONFIRMED', 'BUYER_CONFIRMED', 'PACKING_PHOTO', 'PACKING_VIDEO', 'WAYBILL', 'HANDOVER_PHOTO', 'MEETUP_SET', 'MEETUP_CHECKIN', 'MEETUP_CHECKLIST', 'ISSUE', 'FAILED', 'CANCELLED', 'ADMIN_NOTE', 'RIDER_PHOTO', 'MEETUP_LATE', 'NOT_ARRIVED']),
  source: a.enum(['COURIER_API', 'RIDER_USSD', 'RIDER_SMS', 'RIDER_VOICE', 'RIDER_WEB', 'SELLER_APP', 'BUYER_APP', 'PARK_OFFICE', 'TRUSTED_PERSON', 'SYSTEM', 'ADMIN']),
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
