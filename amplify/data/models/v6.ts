import { a } from "@aws-amplify/backend";

/**
 * v6 models. Register in data/resource.ts: TrustedPerson, BankCheck, DataExportRequest, TrustedLinkView, StatementEmail.
 * Add the User fields at the bottom (USER_V6_FIELDS) to models/user.ts.
 */

/** F6 · someone in Nigeria who receives + checks a delivery for a buyer abroad. */
export const TrustedPerson = a.model({
  ownerId: a.id().required(),
  agreementId: a.id().required(),
  name: a.string().required(),
  phoneE164: a.string().required(),          // +234XXXXXXXXXX for a trusted person; any E.164 for an ABROAD_RECIPIENT
  relationship: a.enum(['PARENT', 'SIBLING', 'SPOUSE', 'FRIEND', 'OTHER']),
  canReport: a.boolean().default(true),
  canRelease: a.boolean().default(false),
  tokenHash: a.string().required(),          // sha256 of the SMS link token; the raw token is never stored
  linkExpiresAt: a.datetime().required(),
  status: a.enum(['INVITED', 'OPENED', 'APPROVED', 'REPORTED', 'REVOKED', 'EXPIRED']),
  checks: a.string().array(),                // ticked check keys
  codeRevealedAt: a.datetime(),
  handoverCode: a.string(),                  // 6-digit code issued to the trusted person on reveal; only the buyer (owner) can read the row
  reportReason: a.string(),
  reportPhotoKeys: a.string().array(),
  actedAt: a.datetime(),
  participants: a.string().array(),
  // ABROAD_RECIPIENT: the person a parcel sent abroad is for (any country's number). They see tracking, confirm it
  // arrived or report a problem; they never see the price or the seller, and never release money themselves.
  role: a.string(),
  email: a.string(),
}).secondaryIndexes(i => [
  i('agreementId').queryField('trustedPeopleByAgreement'),
  i('tokenHash').queryField('trustedPersonByToken'),
]).authorization(allow => [
  allow.ownersDefinedIn('participants').to(['read']),
]).disableOperations(['subscriptions']);

/** F4 · ₦50 bank check for users abroad (replaces the Nigerian SIM check). */
export const BankCheck = a.model({
  userId: a.id().required(),
  reference: a.string().required(),          // CLR-XXXX, shown to the user as the narration
  bankCode: a.string(),
  bankName: a.string(),
  // REVIEW: a new surname with proof for a person at Cleer to check (shared/bank-check-outcome.ts).
  status: a.enum(['PENDING', 'MATCHED', 'MISMATCH', 'EXPIRED', 'REVIEW']),
  // The answer the person sees: MATCHED | CLOSE_MATCH | SURNAME_CHANGED | BUSINESS | NOT_YOURS | ACCOUNT_IN_USE |
  // WRONG_AMOUNT (the check stays open) | SURNAME_ACCEPTED | SURNAME_REFUSED.
  outcome: a.string(),
  receivedAmount: a.float(),
  // A new surname only: the account it came from (the person's own), for staff to add once the proof is accepted.
  senderAccountNumber: a.string(),
  senderBankCode: a.string(),
  proofKey: a.string(),
  senderAccountName: a.string(),
  senderAccountLast4: a.string(),
  nameScore: a.float(),
  refundRef: a.string(),
  payoutDestinationId: a.id(),
  expiresAt: a.datetime().required(),
  participants: a.string().array(),
}).secondaryIndexes(i => [
  i('reference').queryField('bankCheckByReference'),
  i('userId').queryField('bankChecksByUser'),
]).authorization(allow => [
  allow.ownersDefinedIn('participants').to(['read']),
]).disableOperations(['subscriptions']);

/** F8 · NDPA data export request (fulfilled within 72h). */
export const DataExportRequest = a.model({
  userId: a.id().required(),
  status: a.enum(['REQUESTED', 'PROCESSING', 'SENT', 'FAILED']),
  email: a.string(),
  fileKey: a.string(),
  requestedAt: a.datetime().required(),
  sentAt: a.datetime(),
  participants: a.string().array(),
}).secondaryIndexes(i => [i('userId').queryField('dataExportsByUser')])
  .authorization(allow => [allow.ownersDefinedIn('participants').to(['read']), allow.groups(['ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

/** Public shape returned to the trusted person's SMS page (no owner bank, balance or other agreements). */
export const TrustedLinkView = a.customType({
  firstName: a.string(), ownerFirstName: a.string(), item: a.string(), sellerFirstName: a.string(),
  amount: a.float(), status: a.string(), canReport: a.boolean(), canRelease: a.boolean(),
  checks: a.string().array(), handoverCode: a.string(), expiresAt: a.datetime(),
});

/**
 * Paste into models/user.ts (server-owned where marked):
 *   idType: a.string().authorization(serverOwned),          // NIN | BVN
 *   residence: a.string(),                                  // NG | ABROAD
 *   countryIso: a.string(),                                 // ISO-3166 alpha-2 for ABROAD
 *   otpChannel: a.string(),                                 // SMS | WHATSAPP | EMAIL
 *   passkeyEnrolled: a.boolean(),
 *   privacyAnalytics: a.boolean().default(true),
 *   privacyStorefrontSearch: a.boolean().default(true),
 *   privacyDeliveryLocation: a.boolean().default(true),
 *   privacyOffers: a.boolean().default(false),
 *   firstPayoutHoldUntil: a.datetime().authorization(serverOwned),
 *
 * And in data/resource.ts schema:
 *   trustedLinkAction: a.mutation()
 *     .arguments({ token: a.string().required(), action: a.string().required(), payload: a.json() })
 *     .returns(a.json())
 *     .authorization(allow => [allow.publicApiKey()])
 *     .handler(a.handler.function(trustedLink)),
 */

/** F7 · one row per user + month for the monthly statement email (id = `{userId}#{YYYY-MM}`, makes sends idempotent). */
export const StatementEmail = a.model({
  id: a.id().required(),
  userId: a.id().required(),
  month: a.string().required(),
  status: a.enum(['SENT', 'SKIPPED_EMPTY', 'FAILED']),
  messageId: a.string(),
  rowCount: a.integer(),
  error: a.string(),
}).secondaryIndexes(i => [i('month').sortKeys(['status']).queryField('statementEmailsByMonth')])
  .authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

/** v7 · gateway fee Cleer refunded to a buyer because the seller was at fault; taken from the seller's next payout. */
export const FeeRecovery = a.model({
  sellerId: a.id().required(),
  agreementId: a.id().required(),        // the cancelled agreement
  amount: a.float().required(),
  reason: a.string(),
  status: a.enum(['OPEN', 'RECOVERED', 'WAIVED']),
  recoveredOnAgreementId: a.id(),        // the agreement whose payout carries the deduction
  recoveredOnPayoutId: a.string(),       // stable AGREEMENT/MILESTONE entity key, shared by its retries
  recoveredAt: a.datetime(),
  waivedById: a.id(),
  sellerIds: a.string().array(),          // owner field so the seller can see it
  createdAt: a.datetime(),
}).secondaryIndexes(i => [i('sellerId').sortKeys(['createdAt']).queryField('feeRecoveriesBySeller')])
  .authorization(allow => [allow.ownersDefinedIn('sellerIds').identityClaim('sub').to(['read'])]).disableOperations(['subscriptions']);
