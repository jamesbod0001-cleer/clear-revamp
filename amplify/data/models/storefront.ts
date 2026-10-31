import { a } from "@aws-amplify/backend";

/**
 * Storefronts are gated: NIN-verified, 5+ completed transactions, trust ≥ 60, no lost disputes.
 * Creation/publish happens in storefront-action (re-checks eligibility). Listings are public-read.
 */
export const Storefront = a.model({
  ownerId: a.id().required(),
  handle: a.string().required(),      // cleer.ng/s/<handle>
  name: a.string().required(),
  bio: a.string(),
  logo: a.ref('Photo'),
  city: a.string(),
  whatsapp: a.string(),
  instagram: a.string(),
  status: a.enum(['DRAFT', 'LIVE', 'PAUSED', 'SUSPENDED']),
  isRegisteredBusiness: a.boolean(),  // CAC approved → badge
  views: a.integer().default(0),
  listings: a.hasMany('Listing', 'storefrontId'),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("handle").queryField("storefrontByHandle"),
  index("ownerId").queryField("storefrontByOwner"),
]).authorization(allow => [
  allow.guest().to(['read']),
  allow.publicApiKey().to(['read']), // public /s/:handle page (signed-out buyers)
  allow.authenticated().to(['read']),
  allow.groups(['ADMIN']).to(['read']),
]);

export const Listing = a.model({
  storefrontId: a.id().required(),
  storefront: a.belongsTo('Storefront', 'storefrontId'),
  ownerId: a.id().required(),
  title: a.string().required(),
  description: a.string(),
  price: a.float().required(),
  category: a.string().required(),    // physical_goods | service_work
  photos: a.ref('Photo').array(),
  stock: a.integer(),
  deliveryMethods: a.string().array(),// COURIER | RIDER | BUS | MEETUP
  active: a.boolean().default(true),
  soldCount: a.integer().default(0),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("storefrontId").sortKeys(["createdAt"]).queryField("listingsByStorefront"),
]).authorization(allow => [
  allow.guest().to(['read']),
  allow.publicApiKey().to(['read']), // public /s/:handle page (signed-out buyers)
  allow.authenticated().to(['read']),
  allow.groups(['ADMIN']).to(['read']),
]);

export const StorefrontEligibility = a.customType({
  eligible: a.boolean().required(),
  ninVerified: a.boolean().required(),
  completedCount: a.integer().required(),
  trustScore: a.integer().required(),
  lostDisputes: a.integer().required(),
  missing: a.string().array(),        // human-readable reasons shown in the app
});
