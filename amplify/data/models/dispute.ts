import { a } from "@aws-amplify/backend"

/** v5 replacement: respondent, deadlines, assignment, decision + evidence/messages. */
export const Dispute = a.model({
  // Required fields repeat the model's rule (Amplify needs this once raisedBy has its own rule).
  agreementId: a.id().required().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['create', 'read']), allow.ownerDefinedIn('raisedById').identityClaim('sub').to(['read'])]),
  milestoneId: a.id(),
  raisedById: a.id().required().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['create', 'read']), allow.ownerDefinedIn('raisedById').identityClaim('sub').to(['read'])]),
  respondentId: a.id(),
  reason: a.string().required().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['create', 'read']), allow.ownerDefinedIn('raisedById').identityClaim('sub').to(['read'])]),
  description: a.string().required().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['create', 'read']), allow.ownerDefinedIn('raisedById').identityClaim('sub').to(['read'])]),
  priorReleaseBlocked: a.boolean(),
  priorReleaseBlockReason: a.string(),
  priorAgreementStatus: a.string(),
  evidenceKeys: a.string().array(),   // legacy; new uploads go to DisputeEvidence
  decisionOverdueAt: a.datetime(),
  status: a.enum(['OPEN', 'UNDER_REVIEW', 'RESOLVED', 'DISMISSED']),
  stage: a.enum(['AWAITING_RESPONSE', 'AWAITING_INFO', 'IN_REVIEW', 'DECIDED']),
  respondBy: a.datetime(),            // respondent has 48h; then admin decides on available evidence
  isLateClaim: a.boolean(),           // raised after delivery confirmed / auto-release window
  priority: a.enum(['LOW', 'NORMAL', 'HIGH']),
  assigneeId: a.id(),
  assigneeName: a.string(),
  decision: a.enum(['RELEASE_TO_SELLER', 'REFUND_BUYER', 'SPLIT']),
  splitPercentToSeller: a.integer(),
  // The seller agreed to refund after the item was sent: the buyer sends it back first, and staff arrange the return.
  awaitingReturn: a.boolean(),
  returnPayer: a.string(),          // SELLER | BUYER: who pays the return courier (shared/returns.ts)
  returnBookRequestedAt: a.datetime(),
  // The return courier (shared/return-shipping.ts): its price, the courier, the seller's payment for it and when it is
  // due, and the return delivery once booked. returnState: WAITING_FOR_SELLER | BOOKED | BACK.
  returnPrice: a.float(),
  returnProvider: a.string(),
  returnPaymentId: a.id(),
  returnPayDueAt: a.datetime(),
  returnShipmentId: a.id(),
  returnState: a.string(),
  decisionNote: a.string(),
  decidedById: a.id(),
  decidedAt: a.datetime(),
  participants: a.string().array(),
  lastUpdatedBy: a.string(),
  agreement: a.belongsTo('Agreement', 'agreementId'),
  milestone: a.belongsTo('Milestone', 'milestoneId'),
  // Only the person who raised it reads their own account record here (see Agreement.sender).
  raisedBy: a.belongsTo('User', 'raisedById').authorization(allow => [allow.ownerDefinedIn('raisedById').identityClaim('sub').to(['read'])]),
  evidence: a.hasMany('DisputeEvidence', 'disputeId'),
  messages: a.hasMany('DisputeMessage', 'disputeId'),
}).secondaryIndexes((index) => [
  index("agreementId").queryField("disputesByAgreementId"),
  index("status"),
  index("assigneeId").queryField("disputesByAssignee"),
]).authorization(allow => [
  allow.ownersDefinedIn('participants').identityClaim('sub').to(['create', 'read']),
]);

export const DisputeEvidence = a.model({
  disputeId: a.id().required(),
  dispute: a.belongsTo('Dispute', 'disputeId'),
  agreementId: a.id().required(),
  submittedById: a.string().required(),
  side: a.enum(['BUYER', 'SELLER', 'ADMIN', 'SYSTEM']),
  kind: a.enum(['PHOTO', 'VIDEO', 'DOCUMENT', 'CHAT_EXPORT', 'DELIVERY_PROOF', 'NOTE']),
  key: a.string(),
  note: a.string(),
  sha256: a.string(),
  participants: a.string().array(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("disputeId").sortKeys(["createdAt"]).queryField("evidenceByDispute"),
]).authorization(allow => [
  allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']),
]).disableOperations(['subscriptions']);

export const DisputeMessage = a.model({
  disputeId: a.id().required(),
  dispute: a.belongsTo('Dispute', 'disputeId'),
  senderId: a.string().required(),
  senderRole: a.enum(['BUYER', 'SELLER', 'ADMIN', 'SYSTEM']),
  senderName: a.string(),
  body: a.string().required(),
  participants: a.string().array(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("disputeId").sortKeys(["createdAt"]).queryField("messagesByDispute"),
]).authorization(allow => [
  allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']),
]);
