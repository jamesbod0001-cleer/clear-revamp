// ADD these fields to the Agreement model in amplify/data/models/agreement.ts
//
//   invitedPhone: a.phone(),          // E.164, set by createAgreement from the counterparty number entered
//   linkLocked: a.boolean().default(true),
//   linkSingleUse: a.boolean().default(true),
//   linkExpiresAt: a.datetime(),      // default createdAt + 7 days
//   linkRevokedAt: a.datetime(),
//   linkOpenCount: a.integer().default(0),
//
// And use the existing index("shortCode") via the generated query instead of list+filter (scan):
//   client.models.Agreement.listAgreementByShortCode({ shortCode })
//
// New model for the audit trail shown in "Link activity":
import { a } from "@aws-amplify/backend";

export const LinkEvent = a.model({
  agreementId: a.id().required(),
  type: a.enum(['OPENED', 'BLOCKED_WRONG_NUMBER', 'ACCEPTED', 'REVOKED', 'EXPIRED_ATTEMPT', 'REPORTED']),
  actorId: a.id(),
  device: a.string(),
  city: a.string(),
  participants: a.string().array(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("agreementId").sortKeys(["createdAt"]).queryField("linkEventsByAgreement"),
]).authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]).disableOperations(['subscriptions']);

// New custom operations (data/resource.ts):
//   revokeAgreementLink(agreementId: ID!) → Agreement           (initiator only)
//   regenerateAgreementLink(agreementId: ID!) → Agreement       (new shortCode, clears revoke, resets expiry)
//   verifyCleerLink(url: String!) → { status: GENUINE|EXPIRED|REVOKED|NOT_FOUND|NOT_CLEER, creatorFirstName, createdAt, lockedToMasked }
//      auth: allow.guest() + allow.authenticated(); WAF rate limit
// Protect getAgreementPreview / verifyCleerLink with an AWS WAF rate-based rule (e.g. 100 req / 5 min / IP).
