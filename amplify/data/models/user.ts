import { a } from "@aws-amplify/backend"

/**
 * v5 replacement. New fields marked v2–v5. Server-owned fields (tier, legal name, volume, trust)
 * are read-only to the owner via field-level auth; only functions write them.
 */
const serverOwned = (allow: any) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])];

export const User = a.model({
  id: a.id().required(),
  identityId: a.string().required(),
  phoneNumber: a.string().required(),
  firstName: a.string().required(),
  lastName: a.string().required(),
  email: a.string(),
  isEmailVerified: a.boolean(),
  profilePicture: a.ref('Photo'),

  flutterwaveCustomerId: a.string().required(),
  flutterwavePaymentMethodIds: a.string().array(),
  deviceToken: a.string(),

  // v5 — identity + limits
  kycTier: a.string().authorization(serverOwned), // PHONE | NIN | BUSINESS (null = PHONE)
  legalFirstName: a.string().authorization(serverOwned),
  legalLastName: a.string().authorization(serverOwned),
  nameLocked: a.boolean().authorization(serverOwned),
  ninVerifiedAt: a.datetime().authorization(serverOwned),
  businessName: a.string().authorization(serverOwned),
  lifetimeVolume: a.float().authorization(serverOwned), // sum of FUNDED agreement amounts, both sides
  accountStatus: a.string().authorization(serverOwned), // ACTIVE | PAUSED | FROZEN | CLOSED

  // v6 — ID choice, diaspora, privacy
  idType: a.string().authorization(serverOwned),           // NIN | BVN
  residence: a.string(),                                   // NG | ABROAD
  countryIso: a.string(),
  otpChannel: a.string(),                                  // SMS | WHATSAPP | EMAIL
  passkeyEnrolled: a.boolean(),
  privacyAnalytics: a.boolean().default(true),
  privacyStorefrontSearch: a.boolean().default(true),
  privacyDeliveryLocation: a.boolean().default(true),
  privacyOffers: a.boolean().default(false),
  statementEmail: a.boolean().default(true),   // v6 F7 monthly statement email (opt-out)
  lastStatementSendAt: a.datetime().authorization(serverOwned),
  firstPayoutHoldUntil: a.datetime().authorization(serverOwned),

  // v4 — levels + trust (recomputed by log-agreement-status)
  trustScore: a.integer().authorization(serverOwned),
  completedCount: a.integer().authorization(serverOwned),
  lostDisputes: a.integer().authorization(serverOwned),
  level: a.string().authorization(serverOwned), // BRONZE | SILVER | GOLD | PLATINUM

  // v2 — referrals
  referralCode: a.string().authorization(serverOwned),
  referredByCode: a.string(),
  referralBalance: a.float().authorization(serverOwned),

  initiatedAgreements: a.hasMany('Agreement', 'initiatorId'),
  sentAgreements: a.hasMany('Agreement', 'senderId'),
  receivedAgreements: a.hasMany('Agreement', 'recipientId'),
  payoutDestinations: a.hasMany('PayoutDestination', 'userId'),
  disputes: a.hasMany('Dispute', 'raisedById'),
}).identifier(['id']).secondaryIndexes((index) => [
  index("phoneNumber").queryField("userByPhone"),
]).authorization(allow => [
  allow.ownerDefinedIn('id').identityClaim('sub'),
  allow.groups(['ADMIN']).to(['read']),
]);
