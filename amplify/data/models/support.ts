import { a } from "@aws-amplify/backend";

export const SupportThread = a.model({
  userId: a.id().required(),
  status: a.enum(['AI', 'WAITING_HUMAN', 'HUMAN', 'RESOLVED']),
  assignedAdminId: a.id(),
  assignedAdminName: a.string(),
  subject: a.string(),
  handoffSummary: a.string(), // AVA's note for whoever picks this up
  agreementId: a.id(), // optional context
  messages: a.hasMany('SupportMessage', 'threadId'),
  participants: a.string().array(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("status").sortKeys(["createdAt"]).queryField("supportThreadsByStatus"), // admin queue
]).authorization(allow => [
  allow.ownersDefinedIn('participants').identityClaim('sub'),
  allow.group('ADMIN'),
]);

export const SupportMessage = a.model({
  threadId: a.id().required(),
  thread: a.belongsTo('SupportThread', 'threadId'),
  sender: a.enum(['USER', 'AI', 'ADMIN', 'SYSTEM']),
  senderName: a.string(),
  text: a.string().required(),
  attachmentKey: a.string(),
  participants: a.string().array(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("threadId").sortKeys(["createdAt"]).queryField("supportMessagesByThread"),
]).authorization(allow => [
  allow.ownersDefinedIn('participants').identityClaim('sub'),
  allow.group('ADMIN'),
]);

// Custom mutation: askSupportAgent(threadId: ID!, message: String!) → { reply: String, handoff: Boolean }
//   handler: functions/support-ai-agent
