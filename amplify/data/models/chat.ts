import { a } from "@aws-amplify/backend";

/**
 * Per-agreement chat between buyer and seller. Clients create messages directly (owner auth);
 * scan-chat-message (DynamoDB stream) flags off-platform payment attempts and posts a SYSTEM warning.
 */
export const AgreementMessage = a.model({
  agreementId: a.id().required(),
  agreement: a.belongsTo('Agreement', 'agreementId'),
  senderId: a.string().required(),
  kind: a.enum(['TEXT', 'PHOTO', 'SYSTEM', 'WARNING']),
  body: a.string(),
  photo: a.ref('Photo'),
  flagged: a.boolean(),
  flagReason: a.string(),           // FAKE_STAFF | ACCOUNT_NUMBER | PAY_DIRECT | PHONE_NUMBER | EXTERNAL_LINK
  // On a WARNING: who sent the message it is about, so only the other person is offered "Report".
  aboutUserId: a.string(),
  readBy: a.string().array(),
  participants: a.string().array(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("agreementId").sortKeys(["createdAt"]).queryField("messagesByAgreement"),
]).authorization(allow => [
  allow.ownersDefinedIn('participants').identityClaim('sub').to(['create', 'read']),
]);
