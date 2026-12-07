import { a } from "@aws-amplify/backend";

export const SupportThread = a.model({
  userId: a.id().required(),
  status: a.enum(['AI', 'WAITING_HUMAN', 'HUMAN', 'RESOLVED']),
  assignedAdminId: a.id(),
  assignedAdminName: a.string(),
  subject: a.string(),
  channel: a.enum(['IN_APP', 'WHATSAPP']),
  channelAddress: a.string(),
  channelAccountId: a.string(),
  channelPhoneNumberId: a.string(),
  channelRevision: a.integer(),
  lastInboundAt: a.datetime(),
  handoffSummary: a.string(), // AVA's note for whoever picks this up
  archivedAt: a.datetime(), // set when Ava's chat is archived after idle (kept for the record, not shown as the current chat)
  lastHumanReplyAt: a.datetime(), // staff own the chat only while recently active (see shared/support-routing.ts)
  agreementId: a.id(), // optional context
  messages: a.hasMany('SupportMessage', 'threadId'),
  participants: a.string().array(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("status").sortKeys(["createdAt"]).queryField("supportThreadsByStatus"), // admin queue
]).authorization(allow => [
  allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']),
]);

export const SupportMessage = a.model({
  threadId: a.id().required(),
  thread: a.belongsTo('SupportThread', 'threadId'),
  sender: a.enum(['USER', 'AI', 'ADMIN', 'SYSTEM']),
  senderName: a.string(),
  text: a.string().required(),
  attachmentKey: a.string(),
  channel: a.enum(['IN_APP', 'WHATSAPP']),
  channelAddress: a.string(),
  channelPhoneNumberId: a.string(),
  channelRevision: a.integer(),
  requestActor: a.string(),
  providerMessageId: a.string(),
  deliveryStatus: a.string(),
  deliveryRank: a.integer(),
  deliveryAt: a.datetime(),
  participants: a.string().array(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("threadId").sortKeys(["createdAt"]).queryField("supportMessagesByThread"),
]).authorization(allow => [
  allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']),
]);

// Custom mutation: askSupportAgent(threadId: ID!, message: String!) → { reply: String, handoff: Boolean }
//   handler: functions/support-ai-agent
// Staff access and all writes go through permission-checked backend actions.
