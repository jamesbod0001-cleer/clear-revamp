import { a } from "@aws-amplify/backend"

/** v5 replacement: respondent, deadlines, assignment, decision + evidence/messages. */
export const Dispute = a.model({
  agreementId: a.id().required(),
  milestoneId: a.id(),
  raisedById: a.id().required(),
  respondentId: a.id(),
  reason: a.string().required(),
  description: a.string().required(),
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
  decisionNote: a.string(),
  decidedById: a.id(),
  decidedAt: a.datetime(),
  participants: a.string().array(),
  lastUpdatedBy: a.string(),
  agreement: a.belongsTo('Agreement', 'agreementId'),
  milestone: a.belongsTo('Milestone', 'milestoneId'),
  raisedBy: a.belongsTo('User', 'raisedById'),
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
