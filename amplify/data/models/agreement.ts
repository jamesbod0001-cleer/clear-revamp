import { a } from "@aws-amplify/backend"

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
  statusReason: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]), // v5 — e.g. LIMIT_EXCEEDED, set by track-account-volume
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
  feeWaived: a.boolean().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  // v5 — delivery
  deliveryMethod: a.enum(['COURIER', 'RIDER', 'BUS', 'MEETUP', 'DIGITAL']),
  activeShipmentId: a.id().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  autoReleaseBlocked: a.boolean().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  // v6 — inspection windows + urgency
  isPerishable: a.boolean().default(false),
  inspectionWindowSec: a.integer(),
  remindersSent: a.string().array(),
  trustedPersonId: a.id().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  autoReleaseBlockReason: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  storefrontListingId: a.id(),
  paymentLinkId: a.id(),
  // v5 — payouts: held after 3 failures or a name mismatch until finance retries (admin-action payout.retry)
  payoutHold: a.boolean().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  payoutHoldReason: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  payoutAttemptsBase: a.integer().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  preDisputeStatus: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  completionCountedAt: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  splitRefundDone: a.boolean().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  // v7 — acceptance before payment, deadlines, cancellation. Participants can read these fields but only functions can write them.
  acceptBy: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  acceptedAt: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  payBy: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  fundedAt: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  deliverBy: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  noDeliveryNotifiedAt: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  cancelRequestedById: a.id().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  cancelRequestedAt: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  cancelRequestReason: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  cancelRespondBy: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  cancelRequestStatus: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]), // PENDING | DECLINED | REVIEW | APPROVED | REVIEW_REJECTED | EXPIRED | WITHDRAWN
  cancelReason: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]), // UNPAID | PAY_EXPIRED | NOT_ACCEPTED | BUYER_BEFORE_ACCEPT | SELLER_DECLINED | MUTUAL | SELLER_CANCEL | SELLER_NO_DELIVERY | DISPUTE_BUYER | PROHIBITED | ADMIN
  cancelledAt: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  adminFeeToBuyer: a.boolean().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  adminRecoverFee: a.boolean().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),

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
