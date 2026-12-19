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
  // Where couriers collect from by default, so a buyer paying this person can be shown a courier price. Owner only.
  courierPickup: a.json().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  // Riders this seller used before ([{ name, phone, phoneType, lang }], newest first, at most 5): one tap to reuse.
  // The buyer's last delivery address, sealed like the one on a deal: prefilled next time, shown only to them.
  savedDropoff: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  savedRiders: a.json().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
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
  // CBN tiered KYC (limits.ts): what the account has used of today's allowance, the Lagos date that is for, and
  // when a second ID number (the BVN after a NIN, or the reverse) was verified, which makes the account Tier 2.
  dayVolume: a.float().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  dayVolumeDate: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  secondIdAt: a.datetime().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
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
  // Star rating others gave this person (revealed ratings, one per rater; see shared/rating-summary.ts). Server-written.
  ratingAvg: a.float().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  ratingCount: a.integer().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  /** Running total of Trust Score penalties and bonuses that the base formula does not cover (e.g. -5 for cancelling an accepted, unfunded agreement). Written only by server functions. */
  trustAdjust: a.integer().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  /** 30-day admin suspension: set by user.suspend, cleared by the hourly expiry sweep. */
  suspendedUntil: a.datetime().authorization(allow => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  suspendCategory: a.string().authorization(allow => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  suspendReason: a.string().authorization(allow => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  level: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]), // BRONZE | SILVER | GOLD | PLATINUM

  // v2 — referrals
  referralCode: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  referralCodeLegacy: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]), // old long code, still honoured
  referredByCode: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  referralRewardedId: a.string().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  referralBalance: a.float().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),
  // This email or phone was on an account that has since closed: no sign-up offer or referral a second time. Server-written.
  returningContact: a.boolean().authorization((allow) => [allow.ownerDefinedIn('id').identityClaim('sub').to(['read'])]),

  initiatedAgreements: a.hasMany('Agreement', 'initiatorId'),
  sentAgreements: a.hasMany('Agreement', 'senderId'),
  receivedAgreements: a.hasMany('Agreement', 'recipientId'),
  payoutDestinations: a.hasMany('PayoutDestination', 'userId'),
  disputes: a.hasMany('Dispute', 'raisedById'),
}).identifier(['id']).secondaryIndexes((index) => [
  index("phoneNumber").queryField("userByPhone"),
  // One storage identity belongs to one account (checked when a profile is first created).
  index("identityId").queryField("userByIdentityId"),
]).authorization(allow => [
  allow.ownerDefinedIn('id').identityClaim('sub'),
]);
