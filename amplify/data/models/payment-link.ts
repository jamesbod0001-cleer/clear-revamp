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
}).secondaryIndexes((index) => [
  index("ownerId").sortKeys(["createdAt"]).queryField("paymentLinksByOwner"),
  index("handle").sortKeys(["slug"]).queryField("paymentLinkBySlug"),
]).authorization(allow => [
  // Public visitors use publicLookup('paymentLink'), which returns only the fields a buyer needs.
  allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']),
]).disableOperations(['subscriptions']);

export const ReferralWithdrawal = a.model({
  userId: a.id().required(),
  amount: a.float().required(),
  reference: a.string().required(),
  flutterwaveId: a.string(),
  status: a.enum(['PENDING', 'SUCCESSFUL', 'FAILED']),
  failureReason: a.string(),
  participants: a.string().array(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [index("reference").queryField("referralWithdrawalByReference")])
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
