import { a } from "@aws-amplify/backend";

// ---- Wallet (double-entry ledger; balance is derived, never client-written) ----
export const WalletLedger = a.model({
  userId: a.id().required(),
  type: a.enum(['RELEASE_IN', 'TOPUP_IN', 'REFERRAL_IN', 'CASHBACK_IN', 'ESCROW_OUT', 'WITHDRAW_OUT', 'REVERSAL']),
  amount: a.float().required(), // + in, − out
  agreementId: a.id(),
  reference: a.string().required(), // idempotency key (e.g. flutterwave tx ref)
  description: a.string(),
  participants: a.string().array(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("userId").sortKeys(["createdAt"]).queryField("walletLedgerByUser"),
  index("reference").queryField("walletLedgerByReference"),
]).authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]).disableOperations(['subscriptions']);
// Add to User: walletBalance: a.float().default(0) (updated ONLY by ledger-writer function in a DynamoDB transaction),
//              keepReleasedInWallet: a.boolean().default(false)
// release-funds: if recipient.keepReleasedInWallet → RELEASE_IN ledger row instead of payout.
// Mutations: withdrawWallet(amount) → process-payouts (WALLET); fundAgreementFromWallet(agreementId).
// ⚠ Holding customer balances may require CBN licensing (PSSP / MMO) or a licensed partner wallet (e.g. Flutterwave/Paystack virtual accounts). Confirm with compliance.

// ---- Levels ----
// Add to User: level: a.enum(['BRONZE','SILVER','GOLD','PLATINUM']), completedCount: a.integer().default(0), lostDisputes: a.integer().default(0)
// Recompute in log-agreement-status on RELEASED / dispute resolution. Perks read level server-side:
//   auto-release window (evaluate-deadlines), fee cashback (CASHBACK_IN ledger row), support priority (SupportThread.priority).

// ---- Promos ----
export const Promo = a.model({
  userId: a.id().required(),
  kind: a.enum(['FIRST_FREE', 'WINBACK', 'EXIT_OFFER']),
  label: a.string().required(),
  maxAmount: a.float().required(),
  usesLeft: a.integer().default(1),
  expiresAt: a.datetime(),
  participants: a.string().array(),
}).secondaryIndexes((index) => [index("userId").queryField("promosByUser")])
  .authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]).disableOperations(['subscriptions']);
// FIRST_FREE: created in post-confirmation (maxAmount 100000). Fraud: one per BVN/device/bank.
// WINBACK: scheduled function 'detect-dormant' (daily EventBridge) → users with no agreement in 30/45/60 days
//   → create Promo + push + SMS ("Your next transaction is on us"). Stop after 3 nudges.
// createAgreement(promoId?) validates usesLeft/expiry/amount and sets Agreement.feeWaived; Cleer absorbs the gateway fee.

// ---- Exit survey ----
export const ExitSurvey = a.model({
  userId: a.id().required(),
  reason: a.enum(['FEES', 'SLOW', 'DISPUTE', 'RARELY_USE', 'OTHER']),
  outcome: a.enum(['CLAIMED_OFFER', 'PAUSED', 'CONTACTED_SUPPORT', 'CLOSED']),
  createdAt: a.datetime(),
}).authorization(allow => [allow.owner().identityClaim('sub').to(['create']), allow.group('ADMIN')]).disableOperations(['subscriptions']);
// pauseAccount: sets User.status = PAUSED (no marketing, keeps data). closeAccount: blocked while any agreement is open or wallet > 0.

/** One row per person per completed deal, so cashback can't be paid twice. */
export const CashbackCredit = a.model({
  id: a.id().required(),
  userId: a.id().required(),
  agreementId: a.id().required(),
  amount: a.float().required(),
  level: a.string(),
  participants: a.string().array(),
  createdAt: a.datetime(),
}).identifier(['id']).authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]).disableOperations(['subscriptions']);

// Scam shield: one report per reporter per subject (a phone number, bank account number or shop handle).
// Reporters can read their own reports; nobody else can. Counts are served by scam-shield.ts, never who reported.
export const ScamReport = a.model({
  id: a.id().required(),
  subjectKey: a.string().required(),   // PHONE:+234… | ACCOUNT:0123456789 | HANDLE:name
  subjectType: a.string().required(),
  reporterId: a.id().required(),
  reportedUserId: a.id(),              // the Cleer user behind the subject, when there is one
  note: a.string(),
  removedAt: a.datetime(),             // set by staff when a report is false or abusive
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index('subjectKey').sortKeys(['createdAt']).queryField('reportsBySubject'),
]).authorization(allow => [
  allow.ownerDefinedIn('reporterId').identityClaim('sub').to(['read']),
]).disableOperations(['subscriptions']);
