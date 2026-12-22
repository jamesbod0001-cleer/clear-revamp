import { a } from "@aws-amplify/backend";

/**
 * Storefronts are gated: NIN-verified, 5+ completed transactions, trust ≥ 60, no lost disputes.
 * Creation/publish happens in storefront-action (re-checks eligibility). Listings are public-read.
 */
export const Storefront = a.model({
  ownerId: a.id().required(),
  handle: a.string().required(),      // cleerpayments.com/s/<handle>
  name: a.string().required(),
  nameChangedAt: a.datetime(),         // the name changes at most once every 30 days (shared/shop-details.ts)
  bio: a.string(),
  logo: a.ref('Photo'),
  city: a.string(),
  nearbyLatitude: a.float().authorization((allow) => [allow.ownerDefinedIn('ownerId').identityClaim('sub').to(['read'])]),  // owner only: never published
  nearbyLongitude: a.float().authorization((allow) => [allow.ownerDefinedIn('ownerId').identityClaim('sub').to(['read'])]),  // owner only: never published
  // Coarse map cell (about 27 km) of the shared area, so Find a product can look up shops near a buyer without a city name.
  geoCell: a.string().authorization((allow) => [allow.ownerDefinedIn('ownerId').identityClaim('sub').to(['read'])]),
  // How far from the shared area the shop's items are shown in Find (5 or 10 km); empty = the whole city or state.
  reachKm: a.integer(),
  // Buyers may collect from the shop instead of delivery (shown on the shop page).
  offerPickup: a.boolean(),
  // Autopilot: items with no stock left are hidden from the shop page instead of showing as sold out.
  hideSoldOut: a.boolean(),
  // Biz-Bookings (shared/booking-no-show.ts): true = new bookings carry no no-show claim (nor the late-cancel share).
  // Public, because customers see the terms before they book. Set only through storefront-action update.
  bookingNoShowOff: a.boolean(),
  whatsapp: a.string(),
  instagram: a.string(),
  deliveryInfo: a.string(),   // About tab: how the shop delivers
  // Where couriers collect from, used to price delivery for buyers. Owner only: never published.
  pickupPlace: a.json().authorization((allow) => [allow.ownerDefinedIn('ownerId').identityClaim('sub').to(['read'])]),
  courierReady: a.boolean(),  // public: a pickup address is saved, so buyers can be shown courier prices
  returnsInfo: a.string(),
  hours: a.string(),
  status: a.enum(['DRAFT', 'LIVE', 'PAUSED', 'SUSPENDED']),
  isRegisteredBusiness: a.boolean(),  // CAC approved → badge
  views: a.integer().default(0),
  badgeVisits: a.integer().authorization((allow) => [allow.ownerDefinedIn('ownerId').identityClaim('sub').to(['read'])]),  // owner only: never published
  listings: a.hasMany('Listing', 'storefrontId'),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("handle").queryField("storefrontByHandle"),
  index("ownerId").queryField("storefrontByOwner"),
  index("city").queryField("storefrontsByCity"),
  index("geoCell").queryField("storefrontsByGeoCell"),
]).authorization(allow => [
  allow.guest().to(['read']),
  allow.publicApiKey().to(['read']), // public /s/:handle page (signed-out buyers)
  allow.authenticated().to(['read']),
]).disableOperations(['subscriptions']);

/** One item inside a bundle and how many of it the bundle contains. */
export const BundleItem = a.customType({
  listingId: a.id().required(),
  quantity: a.integer().required(),
});

export const Listing = a.model({
  storefrontId: a.id().required(),
  storefront: a.belongsTo('Storefront', 'storefrontId'),
  ownerId: a.id().required(),
  title: a.string().required(),
  description: a.string(),
  price: a.float().required(),
  priceDropAmount: a.float(),
  priceDropEndsAt: a.datetime(),
  lastPriceDropAt: a.datetime(),
  lastPriceIncreaseAt: a.datetime(),
  category: a.string().required(),    // physical_goods | service_work
  collection: a.string(),             // seller's own shelf, e.g. Phones, Laptops
  tag: a.string(),                    // short label on the card, e.g. UK used
  searchWords: a.string(),            // hidden: other names buyers search by (shared/listing-labels.ts)
  photos: a.ref('Photo').array(),
  boostedUntil: a.datetime(),          // paid boost: shown first in Find a product, labelled Sponsored
  videoKey: a.string(),                 // short product video in the seller's storefronts/ folder (≤ 30 MB)
  bundleItems: a.ref('BundleItem').array(), // a bundle: no stock of its own, each item's stock is reserved on payment
  stock: a.integer(),
  preOrderDeliveryDate: a.date(),
  bookingStartsAt: a.datetime(),
  deliveryMethods: a.string().array(),// COURIER | RIDER | BUS | MEETUP
  // The shop's own rider (shared/listing-terms.ts): its fee, paid with the item and held, and 0 (today) to 7 days.
  ownDeliveryFee: a.float(),
  ownDeliveryDays: a.integer(),
  // A service: call-out fee paid with the job, whether parts are in the price, and FIXED or QUOTE (priced after a look).
  callOutFee: a.float(),
  partsIncluded: a.boolean(),
  priceKind: a.string(),
  // Packed parcel for one unit: needed to price courier delivery before the buyer pays.
  weightKg: a.float(),
  lengthCm: a.float(),
  widthCm: a.float(),
  heightCm: a.float(),
  active: a.boolean().default(true),
  soldCount: a.integer().default(0),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("storefrontId").sortKeys(["createdAt"]).queryField("listingsByStorefront"),
]).authorization(allow => [
  allow.guest().to(['read']),
  allow.publicApiKey().to(['read']), // public /s/:handle page (signed-out buyers)
  allow.authenticated().to(['read']),
]).disableOperations(['subscriptions']);

export const StorefrontEligibility = a.customType({
  eligible: a.boolean().required(),
  ninVerified: a.boolean().required(),
  completedCount: a.integer().required(),
  trustScore: a.integer().required(),
  lostDisputes: a.integer().required(),
  missing: a.string().array(),        // human-readable reasons shown in the app
});

export const RestockWatch = a.model({
  listingId: a.id().required(),
  buyerId: a.id().required(),
  state: a.string().required(),
  requestId: a.string().required(),
  requestedAt: a.datetime().required(),
}).secondaryIndexes(index => [
  index('state').sortKeys(['requestedAt']).queryField('restockWatchesByState'),
  index('listingId').sortKeys(['requestedAt']).queryField('restockWatchesByListing'),
]).authorization(allow => [
  allow.ownerDefinedIn('buyerId').identityClaim('sub').to(['read']),
]).disableOperations(['subscriptions']);

// "Your requests" on Find a product: the shops (from Google) a buyer asked about an item from their own WhatsApp or
// phone, and what each answered. Written only by growth-action and the deadline job; the owner may read it.
export const ProductRequest = a.model({
  ownerId: a.id().required(),
  item: a.string().required(),
  area: a.string(),
  shops: a.json(),            // [{ key, name, phone, mapUrl, askedAt, state, remindedAt, agreementId, dealAt, dealNudgedAt }]
  status: a.string().required(), // OPEN | CLOSED
  closedReason: a.string(),   // FOUND | STOPPED | EXPIRED
  openedAt: a.datetime().required(),
  closedAt: a.datetime(),
  nudgedAt: a.datetime(),
  version: a.integer(),       // every write checks it, so the buyer and the deadline job never overwrite each other
  // "Wanted": posted to verified Cleer shops in the buyer's city or state; they answer with offers.
  wanted: a.boolean(),
  city: a.string(),
  state: a.string(),
  budget: a.integer(),
  postedAt: a.datetime(),
  sellersTold: a.integer(),
  offers: a.json(),           // [{ id, sellerId, storeName, handle, price, note, at, state, agreementId, sellerVerified, sellerCompleted, sellerTrust, shopCity, pickup, courier, when }]
  // Find-Ask / Find-Quotes: PRODUCT (default) or SERVICE, and the structured details ({ type } or { includes, when, date }).
  kind: a.string(),
  spec: a.json(),
}).secondaryIndexes(index => [
  index('ownerId').sortKeys(['openedAt']).queryField('productRequestsByOwner'),
  index('status').sortKeys(['openedAt']).queryField('productRequestsByStatus'),
]).authorization(allow => [
  allow.ownerDefinedIn('ownerId').identityClaim('sub').to(['read']),
]).disableOperations(['subscriptions']);

// One shop-wide promo code. Kept out of the public Storefront row so only the owner can read it;
// buyers prove they know it at checkout (storefront-action promoCheck / buyListing).
export const StorePromo = a.model({
  storefrontId: a.id().required(),
  ownerId: a.id().required(),
  code: a.string().required(),
  percent: a.integer().required(),
  endsAt: a.datetime(),
  uses: a.integer().default(0),
  createdAt: a.datetime(),
}).identifier(['storefrontId']).authorization(allow => [
  allow.ownerDefinedIn('ownerId').identityClaim('sub').to(['read']),
]).disableOperations(['subscriptions']);

// Questions on a listing. Only the seller and the asker can read a row; the public sees answered, visible
// questions through publicLookup (listingQuestions) with the asker's first name only. Writes go through storefront-action.
export const ListingQuestion = a.model({
  listingId: a.id().required(),
  storefrontId: a.id().required(),
  sellerId: a.id().required(),
  askerId: a.id().required(),
  question: a.string().required(),
  answer: a.string(),
  answeredAt: a.datetime(),
  hidden: a.boolean().default(false),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index('listingId').sortKeys(['createdAt']).queryField('questionsByListing'),
  index('sellerId').sortKeys(['createdAt']).queryField('questionsBySeller'),
]).authorization(allow => [
  allow.ownerDefinedIn('sellerId').identityClaim('sub').to(['read']),
  allow.ownerDefinedIn('askerId').identityClaim('sub').to(['read']),
]).disableOperations(['subscriptions']);

// Shop staff. The owner invites a Cleer user by phone; they accept. Staff act on the shop through storefront-action
// (asStoreId) and delivery-action, limited by role. They never touch money, bank details or shop settings.
export const StoreStaff = a.model({
  storefrontId: a.id().required(),
  ownerId: a.id().required(),
  staffUserId: a.id().required(),
  role: a.enum(['LISTINGS', 'SHIPPING']),
  status: a.enum(['INVITED', 'ACTIVE', 'REMOVED']),
  invitedAt: a.datetime(),
  acceptedAt: a.datetime(),
}).secondaryIndexes((index) => [
  index('storefrontId').queryField('staffByStore'),
  index('staffUserId').queryField('staffByUser'),
]).authorization(allow => [
  allow.ownerDefinedIn('ownerId').identityClaim('sub').to(['read']),
  allow.ownerDefinedIn('staffUserId').identityClaim('sub').to(['read']),
]).disableOperations(['subscriptions']);

// A paid boost, bought from the seller's Cleer rewards balance. Written with the balance debit in one transaction.
export const ListingBoost = a.model({
  listingId: a.id().required(),
  storefrontId: a.id().required(),
  ownerId: a.id().required(),
  amount: a.float().required(),
  startsAt: a.datetime().required(),
  endsAt: a.datetime().required(),
  // Paused by Cleer staff (admin console › Sellers & stores): not shown as Sponsored meanwhile. No refund, no days added.
  pausedAt: a.datetime(),
  pausedById: a.id(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index('ownerId').sortKeys(['createdAt']).queryField('boostsByOwner'),
]).authorization(allow => [
  allow.ownerDefinedIn('ownerId').identityClaim('sub').to(['read']),
]).disableOperations(['subscriptions']);

// A seller's lowest price for one item ("Ava will not sell below", prototype v2 Sell on WhatsApp). Kept off the public
// Listing row so buyers never see it; only the seller may read it. Written only by storefront-action (setListingFloor)
// and read by the WhatsApp assistant through shared/wa-bot/listing-floor.ts.
export const ListingFloor = a.model({
  listingId: a.id().required(),
  storefrontId: a.id().required(),
  ownerId: a.id().required(),
  floor: a.float().required(),
}).identifier(['listingId']).secondaryIndexes((index) => [
  index('storefrontId').queryField('listingFloorsByStorefront'),
]).authorization(allow => [
  allow.ownerDefinedIn('ownerId').identityClaim('sub').to(['read']),
]).disableOperations(['subscriptions']);
