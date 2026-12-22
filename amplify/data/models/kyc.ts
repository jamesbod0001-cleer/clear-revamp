import { a } from "@aws-amplify/backend";

/**
 * Identity (NIN + selfie) and business (CAC) verification, plus account-limit bookkeeping.
 * Clients only READ these; writes happen in verify-identity / verify-business / admin-action.
 */
/** One row per verified NIN/BVN. The hash is the key, so two accounts can't claim one identity even at the same moment. */
export const IdentityClaim = a.model({
  id: a.id().required(),
  userId: a.id().required(),
  createdAt: a.datetime(),
}).identifier(['id']).authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

export const IdentityVerification = a.model({
  userId: a.id().required(),
  idType: a.enum(['NIN', 'BVN']),
  ninLast4: a.string(),
  ninHash: a.string(),          // HMAC-SHA256(nin, NIN_PEPPER) — dedupe across accounts, never the raw NIN
  canonicalHash: a.string(),
  adultVerified: a.boolean(),
  legalFirstName: a.string(),
  legalLastName: a.string(),
  provider: a.string(),
  providerRef: a.string(),
  status: a.enum(['PENDING', 'VERIFIED', 'FAILED', 'MANUAL_REVIEW']),
  nameMatchScore: a.float(),
  livenessScore: a.float(),
  livenessPassed: a.boolean(),
  faceMatchScore: a.float(),
  selfieKey: a.string(),
  failureReason: a.string(),    // NIN_NOT_FOUND | NAME_MISMATCH | LIVENESS_FAILED | NIN_IN_USE | POSSIBLE_DUPLICATE | FACE_CHECK_UNAVAILABLE
  /** HMAC of the register's name and date of birth: the same person behind a NIN on one account and a BVN on another. */
  personHash: a.string(),
  personVariantHash: a.string(),
  /** For a POSSIBLE_DUPLICATE review: the account already verified with the same name and date of birth. Staff only. */
  possibleDuplicateOf: a.id(),
  /** A NIN "not found" that a plain register lookup confirmed, so the same number is not paid for again that day. */
  registerChecked: a.boolean(),
  /** The register's own photo (vault, kyc/), saved when the automatic selfie comparison failed, for a reviewer. */
  registerPhotoKey: a.string(),
  reviewedById: a.id(),
  reviewNote: a.string(),
  participants: a.string().array(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("userId").sortKeys(["createdAt"]).queryField("identityVerificationsByUser"),
  index("ninHash").queryField("identityVerificationsByNinHash"),
  index("status").sortKeys(["createdAt"]).queryField("identityVerificationsByStatus"),
]).authorization(allow => [
  allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']),
]).disableOperations(['subscriptions']);

export const BusinessVerification = a.model({
  userId: a.id().required(),
  type: a.enum(['BN', 'RC']),
  number: a.string().required(),
  registeredName: a.string(),
  registryStatus: a.string(),
  role: a.string(),             // proprietor | partner | director | shareholder
  documentKeys: a.string().array(),
  /** Tax ID (TIN), optional: given by the business on the form, not checked with FIRS. */
  tin: a.string(),
  status: a.enum(['SUBMITTED', 'UNDER_REVIEW', 'APPROVED', 'REJECTED']),
  reviewedById: a.id(),
  reviewNote: a.string(),
  participants: a.string().array(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("userId").sortKeys(["createdAt"]).queryField("businessVerificationsByUser"),
  index("status").sortKeys(["createdAt"]).queryField("businessVerificationsByStatus"),
]).authorization(allow => [
  allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']),
]).disableOperations(['subscriptions']);

/** One row per (agreement, user) the first time it is FUNDED. id = `${agreementId}#${userId}` → idempotent. */
export const VolumeLedger = a.model({
  status: a.enum(['RESERVED', 'COUNTED', 'RELEASED']),
  id: a.id().required(),
  userId: a.id().required(),
  agreementId: a.id().required(),
  amount: a.float().required(),
  createdAt: a.datetime(),
}).identifier(['id']).authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

export const AccountLimit = a.customType({
  tier: a.string().required(),     // PHONE | NIN | BUSINESS
  limit: a.float().required(),
  used: a.float().required(),
  remaining: a.float().required(),
  nextTier: a.string(),
  nextLimit: a.float(),
});

export const IdentityResult = a.customType({
  status: a.string().required(),   // VERIFIED | FAILED | MANUAL_REVIEW
  reason: a.string(),
  legalFirstName: a.string(),
  legalLastName: a.string(),
  attemptsLeft: a.integer(),
  // Only for the holder of an ID that another account is verified with (their selfie matched it): that account's
  // number, masked, when it opened, and whether it is on the number this account signed up with.
  otherAccountPhone: a.string(),
  otherAccountSince: a.string(),
  otherAccountSameNumber: a.boolean(),
});

/** previewIdentity: masked only, never the full name or date of birth. found=false for every refusal alike. */
export const IdentityPreview = a.customType({
  found: a.boolean().required(),
  maskedName: a.string(),
  ageBand: a.string(),
  state: a.string(),
  idLast3: a.string(),
});

export const BusinessLookup = a.customType({
  found: a.boolean().required(),
  registeredName: a.string(),
  registryStatus: a.string(),
  type: a.string(),
  number: a.string(),
  nameOnRecord: a.boolean(),        // caller's legal name appears among proprietors/directors
});

/** Short server-side mutex. No identifiers, provider data or media are held here. */
export const IdentityVerificationLease = a.model({
  id: a.id().required(),
  token: a.string().required(),
  expiresAt: a.datetime().required(),
}).authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

/** Verification lock after repeated failures. Only functions write it; staff unlock through admin-action. */
export const IdentityLock = a.model({
  id: a.id().required(), // the user's sub
  lockedAt: a.datetime(),
  unlockedAt: a.datetime(),
  unlockedBy: a.string(),
}).authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);
