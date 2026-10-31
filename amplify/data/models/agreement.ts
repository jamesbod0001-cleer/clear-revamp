import { a } from "@aws-amplify/backend"

/** v7: participants can read but never write these; only functions (cancel flow, webhooks, admin) set them. */
const serverOwned = (allow: any) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])];

/** v5 replacement. Adds v2–v4 snippet fields plus delivery + limit-guard fields. */
export const Agreement = a.model({
  shortCode: a.string().required(),
  amount: a.float().required(),
  currency: a.string().required(),
  disbursementType: a.enum(['ONE_TIME', 'MILESTONES']),
  category: a.string().required(),
  expectedReleaseDate: a.date(),
  description: a.string().required(),
  participants: a.string().array(),
  lastUpdatedBy: a.string(),
  initiatorId: a.id().required(),
  initiatorRole: a.enum(['SENDER', 'RECIPIENT']),
  senderId: a.id(),
  recipientId: a.id(),
  recipientAccountNumber: a.string().required(),
  recipientBankCode: a.string().required(),
  status: a.enum(['DRAFT', 'AWAITING_RECIPIENT', 'AWAITING_FUNDING', 'FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'CANCELLED', 'REJECTED', 'RELEASED', 'DISPUTED']),
  statusReason: a.string(), // v5 — e.g. LIMIT_EXCEEDED, set by track-account-volume
  physicalDeliveryContext: a.ref('PhysicalDeliveryContext'),

  activeMilestoneId: a.id(),
  activeMilestoneStatus: a.string(),
  activeMilestoneName: a.string(),
  activeMilestoneAmount: a.float(),
  activeMilestoneExpectedReleaseDate: a.date(),
  releaseEligibleAt: a.datetime(),

  // v1 — fees + reminders
  feeBearer: a.enum(['SENDER', 'SPLIT', 'RECIPIENT']),
  lastReminderAt: a.datetime(),
  // v3 — link security
  invitedPhone: a.phone(),
  linkLocked: a.boolean().default(true),
  linkSingleUse: a.boolean().default(true),
  linkExpiresAt: a.datetime(),
  linkRevokedAt: a.datetime(),
  linkOpenCount: a.integer().default(0),
  // v4 — promos
  promoId: a.id(),
  feeWaived: a.boolean(),
  // v5 — delivery
  deliveryMethod: a.enum(['COURIER', 'RIDER', 'BUS', 'MEETUP', 'DIGITAL']),
  activeShipmentId: a.id(),
  autoReleaseBlocked: a.boolean().default(false),
  // v6 — inspection windows + urgency
  isPerishable: a.boolean().default(false),
  inspectionWindowSec: a.integer(),
  remindersSent: a.string().array(),
  trustedPersonId: a.id(),
  autoReleaseBlockReason: a.string(),
  storefrontListingId: a.id(),
  paymentLinkId: a.id(),
  // v5 — payouts: held after 3 failures or a name mismatch until finance retries (admin-action payout.retry)
  payoutHold: a.boolean().default(false),
  payoutHoldReason: a.string(),
  payoutAttemptsBase: a.integer().default(0),
  splitRefundDone: a.boolean().default(false),
  // v7 — acceptance before payment, deadlines, cancellation (server-written only)
  acceptBy: a.datetime().authorization(serverOwned),
  acceptedAt: a.datetime().authorization(serverOwned),
  payBy: a.datetime().authorization(serverOwned),
  fundedAt: a.datetime().authorization(serverOwned),
  deliverBy: a.datetime().authorization(serverOwned),
  noDeliveryNotifiedAt: a.datetime().authorization(serverOwned),
  cancelRequestedById: a.id().authorization(serverOwned),
  cancelRequestedAt: a.datetime().authorization(serverOwned),
  cancelRequestReason: a.string().authorization(serverOwned),
  cancelRespondBy: a.datetime().authorization(serverOwned),
  cancelRequestStatus: a.enum(['PENDING', 'DECLINED', 'REVIEW', 'APPROVED', 'REVIEW_REJECTED', 'EXPIRED', 'WITHDRAWN']).authorization(serverOwned),
  cancelReason: a.enum(['UNPAID', 'PAY_EXPIRED', 'NOT_ACCEPTED', 'BUYER_BEFORE_ACCEPT', 'SELLER_DECLINED', 'MUTUAL', 'SELLER_CANCEL', 'SELLER_NO_DELIVERY', 'DISPUTE_BUYER', 'PROHIBITED', 'ADMIN']).authorization(serverOwned),
  cancelledAt: a.datetime().authorization(serverOwned),
  adminFeeToBuyer: a.boolean().authorization(serverOwned),
  adminRecoverFee: a.boolean().authorization(serverOwned),

  milestones: a.hasMany('Milestone', 'agreementId'),
  disputes: a.hasMany('Dispute', 'agreementId'),
  payouts: a.hasMany('Payout', 'agreementId'),
  refunds: a.hasMany('Refund', 'agreementId'),
  ratings: a.hasMany('Rating', 'agreementId'),
  shipments: a.hasMany('Shipment', 'agreementId'),
  messages: a.hasMany('AgreementMessage', 'agreementId'),
  initiator: a.belongsTo('User', 'initiatorId'),
  sender: a.belongsTo('User', 'senderId'),
  recipient: a.belongsTo('User', 'recipientId'),
  payoutDestination: a.belongsTo('PayoutDestination', ['recipientAccountNumber', 'recipientBankCode']),
  transactions: a.hasMany('Transaction', 'agreementId'),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("shortCode"),
  index("status").sortKeys(["createdAt"]).queryField("agreementsByStatus"),
  index("cancelRequestStatus").sortKeys(["createdAt"]).queryField("agreementsByCancelRequestStatus"),
]).authorization(allow => [
  allow.ownersDefinedIn('participants').identityClaim('sub'),
  allow.groups(['ADMIN']).to(['read']),
]);
