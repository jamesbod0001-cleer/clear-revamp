import { a } from "@aws-amplify/backend"

/** v5 replacement: respondent, deadlines, assignment, decision + evidence/messages. */
export const Dispute = a.model({
  // Required fields repeat the model's rule (Amplify needs this once raisedBy has its own rule), and staff read them too:
  // once any field has a staff-only rule (assigneeId), Amplify requires every required field to be readable by that group.
  agreementId: a.id().required().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['create', 'read']), allow.ownerDefinedIn('raisedById').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  milestoneId: a.id(),
  raisedById: a.id().required().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['create', 'read']), allow.ownerDefinedIn('raisedById').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  respondentId: a.id(),
  reason: a.string().required().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['create', 'read']), allow.ownerDefinedIn('raisedById').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
  description: a.string().required().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['create', 'read']), allow.ownerDefinedIn('raisedById').identityClaim('sub').to(['read']), allow.groups(['ADMIN']).to(['read'])]),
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
  // The staff member's id and full name are for staff only (read through admin-query); the parties get "Funmi A." from dispute-action 'reviewer' (shared/dispute-reviewer.ts).
  assigneeId: a.id().authorization(allow => [allow.groups(['ADMIN']).to(['read'])]),
  assigneeName: a.string().authorization(allow => [allow.groups(['ADMIN']).to(['read'])]),
  decision: a.enum(['RELEASE_TO_SELLER', 'REFUND_BUYER', 'SPLIT']),
  splitPercentToSeller: a.integer(),
  // The seller agreed to refund after the item was sent: the buyer sends it back first, and staff arrange the return.
  awaitingReturn: a.boolean(),
  returnPayer: a.string(),          // SELLER | BUYER: who pays the return courier (shared/returns.ts)
  returnBookRequestedAt: a.datetime(),
  // The return courier (shared/return-shipping.ts). returnState: WAITING_FOR_SELLER | BOOKED | BACK. returnInfo (one
  // JSON field, to keep the schema's types small): { price, provider, paymentId, payDueAt, shipmentId }.
  returnState: a.string(),
  returnInfo: a.json(),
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
  index("raisedById").queryField("disputesByRaiser"),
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
