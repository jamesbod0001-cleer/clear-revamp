import { a } from "@aws-amplify/backend";

/**
 * v5: writes go through growth-action (server-generated slug, server-side price);
 * owners read via participants, buyers read the public page via API key.
 */
export const PaymentLink = a.model({
  ownerId: a.id().required(),
  handle: a.string().required(),
  slug: a.string().required(),
  title: a.string().required(),
  amount: a.float(),                 // null = buyer enters amount (min ₦100)
  category: a.string(),
  monthlyRetainer: a.boolean(),
  // Courier delivery on a fixed-price link: where it is collected from and how heavy it is packed. Owner-only like the rest.
  deliveryEnabled: a.boolean(),
  pickupPlace: a.json(),
  weightKg: a.float(),
  active: a.boolean().default(true),
  views: a.integer().default(0),
  paidCount: a.integer().default(0),
  participants: a.string().array(),
  createdAt: a.datetime(),
  // Pay codes (shared/pay-code-guard.ts). All server-written; owners only read. A link made before pay codes has no
  // guardState and stays open as before.
  payCode: a.string(),               // HEAD45: typed at /pay, said in videos, printed beside the QR
  guardState: a.string(),            // SETUP | PROOF | REVIEW | LIVE | PAUSED | REJECTED
  guardReasons: a.string().array(),  // why a person is checking it (over the photo price, new seller, copy, reports…)
  submittedAt: a.datetime(),         // when it last went to a person's check
  proofCode: a.string(),             // today's code to write beside the item (expires; see RULES.payCodes.proofCodeMs)
  proofCodeAt: a.datetime(),
  proofPhoto: a.string(),            // storefronts/{identity}/paycode/… — buyers see it on the checkout
  proofAt: a.datetime(),
  proofCodeShown: a.string(),        // the code that was asked for in that photo
  photos: a.string().array(),        // the seller's product photos for this link
  photoMarks: a.string().array(),    // their 64-bit difference hashes, to catch copies
  copiedFromLinkId: a.id(),          // this link reused another seller's photos
  copyAlerts: a.json(),              // on the original: [{ linkId, photos, at }] of copies Cleer paused
  reportCount: a.integer(),
  reports: a.json(),                 // the last reports: [{ sawName, at }]
  watchers: a.string().array(),      // buyers who asked to hear when a paused code is checked
  reviewedBy: a.string(),
  reviewedAt: a.datetime(),
  reviewNote: a.string(),
}).secondaryIndexes((index) => [
  index("ownerId").sortKeys(["createdAt"]).queryField("paymentLinksByOwner"),
  index("handle").sortKeys(["slug"]).queryField("paymentLinkBySlug"),
  index("payCode").queryField("paymentLinkByPayCode"),
]).authorization(allow => [
  // Public visitors use publicLookup('paymentLink'), which returns only the fields a buyer needs.
  allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']),
]).disableOperations(['subscriptions']);

/** A product photo's mark (64-bit difference hash) → the first link that used it. Functions only. */
export const PhotoMark = a.model({
  id: a.id().required(),             // the mark, 16 hex characters
  ownerId: a.id().required(),
  linkId: a.id().required(),
  createdAt: a.datetime(),
}).identifier(['id']).authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

// A seller told one of their past customers about Cleer from their own WhatsApp (Bring-2). Server-written only:
// Cleer never sends the message and keeps no phone number. The token goes on the shop link so an open is counted.
export const BringInvite = a.model({
  sellerId: a.id().required(),
  buyerId: a.id().required(),
  firstName: a.string(),
  token: a.string().required(),
  sentAt: a.datetime().required(),
  openedAt: a.datetime(),
  nudgedAt: a.datetime(),
}).authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])])
  .secondaryIndexes(index => [index('sellerId').sortKeys(['sentAt']).queryField('bringInvitesBySeller'), index('token').queryField('bringInviteByToken')])
  .disableOperations(['subscriptions']);

export const ReferralWithdrawal = a.model({
  userId: a.id().required(),
  amount: a.float().required(),
  reference: a.string().required(),
  flutterwaveId: a.string(),
  status: a.enum(['PENDING', 'SUCCESSFUL', 'FAILED']),
  failureReason: a.string(),
  participants: a.string().array(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [index("reference").queryField("referralWithdrawalByReference"),
  index("userId").sortKeys(["createdAt"]).queryField("referralWithdrawalsByUser")])
  .authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]).disableOperations(['subscriptions']);

export const WalletWaitlist = a.model({
  id: a.id().required(),             // userId
  createdAt: a.datetime(),
}).identifier(['id']).authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

export const RetainerReminder = a.model({
  buyerId: a.id().required(),
  linkId: a.id().required(),
  state: a.string().required(),
  nextMonth: a.string().required(),
  generation: a.string().required(),
}).secondaryIndexes(index => [
  index('state').sortKeys(['nextMonth']).queryField('retainerRemindersByMonth'),
]).authorization(allow => [
  allow.ownerDefinedIn('buyerId').identityClaim('sub').to(['read']),
]).disableOperations(['subscriptions']);
