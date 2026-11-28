import { a } from "@aws-amplify/backend"

/**
 * v5 replacement. New fields marked v2–v5. Server-owned fields (tier, legal name, volume, trust)
 * are read-only to the owner via field-level auth; only functions write them.
 */
export const User = a.model({
  id: a.id().required(),
  accountType: a.string().authorization(allow => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]), // EXTERNAL_RIDER has no Cognito login
  identityId: a.string().required(),
  phoneNumber: a.string().required(),
  // Only the profile gateway derives this from authoritative Cognito attributes.
  isPhoneVerified: a.boolean().default(false).authorization(allow => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  firstName: a.string().required(),
  lastName: a.string().required(),
  email: a.string(),
  isEmailVerified: a.boolean(),
  profilePicture: a.ref('Photo'),

  flutterwaveCustomerId: a.string().required(),
  flutterwavePaymentMethodIds: a.string().array(),
  deviceToken: a.string(),
  notificationPreferencesVersion: a.integer().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  shopRemindersOff: a.boolean().authorization(allow => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]), // no warm-lead reminders from shops
  notificationPreferences: a.json().authorization(allow => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  deviceInstallationHash: a.string().authorization(allow => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),

  // v5 — identity + limits
  kycTier: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]), // PHONE | NIN | BUSINESS (null = PHONE)
  legalFirstName: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  legalLastName: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  nameLocked: a.boolean().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  ninVerifiedAt: a.datetime().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  businessName: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  paymentCustomerLiveId: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  paymentCustomerSandboxId: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  reservedVolume: a.float().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  lifetimeVolume: a.float().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]), // sum of FUNDED agreement amounts, both sides
  accountStatus: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]), // ACTIVE | PAUSED | FROZEN | CLOSED

  // v6 — ID choice, diaspora, privacy
  idType: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),           // NIN | BVN
  residence: a.string(),                                   // NG | ABROAD
  countryIso: a.string(),
  otpChannel: a.string(),                                  // SMS | WHATSAPP | EMAIL
  passkeyEnrolled: a.boolean(),
  privacyAnalytics: a.boolean().default(true),
  privacyStorefrontSearch: a.boolean().default(true),
  privacyDeliveryLocation: a.boolean().default(true),
  privacyOffers: a.boolean().default(false),
  completionFollowups: a.boolean().authorization(allow => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  bookingReminders: a.boolean().authorization(allow => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  paymentLinkReminders: a.boolean().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  statementEmail: a.boolean().default(true),   // v6 F7 monthly statement email (opt-out)
  lastStatementSendAt: a.datetime().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  firstPayoutHoldUntil: a.datetime().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),

  // v4 — levels + trust (recomputed by log-agreement-status)
  trustScore: a.integer().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  completedCount: a.integer().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  // When this person last completed a deal. Drives the win-back offer for people who have gone quiet.
  lastDealAt: a.datetime().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  lostDisputes: a.integer().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  level: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]), // BRONZE | SILVER | GOLD | PLATINUM

  // v2 — referrals
  referralCode: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  referralCodeLegacy: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]), // old long code, still honoured
  referredByCode: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  referralRewardedId: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  referralBalance: a.float().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),

  initiatedAgreements: a.hasMany('Agreement', 'initiatorId'),
  sentAgreements: a.hasMany('Agreement', 'senderId'),
  receivedAgreements: a.hasMany('Agreement', 'recipientId'),
  payoutDestinations: a.hasMany('PayoutDestination', 'userId'),
  disputes: a.hasMany('Dispute', 'raisedById'),
}).identifier(['id']).secondaryIndexes((index) => [
  index("phoneNumber").queryField("userByPhone"),
]).authorization(allow => [
  allow.ownerDefinedIn('id').identityClaim('sub'),
]);
