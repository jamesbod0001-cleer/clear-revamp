import { a } from "@aws-amplify/backend";

/** Staff directory, immutable audit trail, dual-approval queue and exception cases for the admin console. */
export const StaffMember = a.model({
  id: a.id().required(),            // Cognito sub
  email: a.email().required(),
  name: a.string().required(),
  role: a.enum(['SUPER_ADMIN', 'SUPERVISOR', 'SUPPORT_AGENT', 'RISK_ANALYST', 'FINANCE_OPS']),
  status: a.enum(['ACTIVE', 'SUSPENDED', 'DEACTIVATED']),
  presence: a.enum(['ONLINE', 'AWAY', 'OFFLINE']),
  skills: a.string().array(),
  refundLimit: a.float(),           // max ₦ this person can refund without a second approver
  shift: a.string(),
  timeZone: a.string(), // IANA zone the shift is read in, e.g. America/New_York. Empty = Africa/Lagos.
  permissionOverrides: a.json(),    // { "<permission>": true|false }
  customerUserId: a.id(),           // employee's customer account, linked by a different authorized reviewer
  deviceInstallationHash: a.string(),
  lastSeenAt: a.datetime(),
}).identifier(['id']).authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

export const StaffAccessGrant = a.model({
  id: a.id().required(), staffId: a.id().required(), permission: a.string().required(),
  approvedById: a.id().required(), expiresAt: a.datetime().required(),
  status: a.enum(['ACTIVE', 'REVOKED']), createdAt: a.datetime(),
}).identifier(['id']).secondaryIndexes(i => [i('staffId').sortKeys(['createdAt']).queryField('grantsByStaff')])
  .authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

export const StaffSecurityPolicy = a.model({
  id: a.id().required(), officeOnly: a.boolean(), allowedCidrs: a.string().array(),
  blockLinkedAccounts: a.boolean(), alertOffShift: a.boolean(), requireMoneyReauth: a.boolean(),
}).identifier(['id']).authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

export const StaffElevation = a.model({
  id: a.id().required(), staffId: a.id().required(), expiresAt: a.datetime().required(),
}).identifier(['id']).authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

export const AdminAuditLog = a.model({
  actorId: a.id().required(),
  actorName: a.string(),
  action: a.string().required(),    // e.g. dispute.decide, user.freeze, staff.role.change
  targetType: a.string(),
  targetId: a.string(),
  before: a.json(),
  after: a.json(),
  reason: a.string(),
  sensitive: a.boolean(),
  ip: a.string(),
  offShift: a.boolean(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("actorId").sortKeys(["createdAt"]).queryField("auditByActor"),
  index("targetId").sortKeys(["createdAt"]).queryField("auditByTarget"),
]).authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

export const ApprovalRequest = a.model({
  requestedById: a.id().required(),
  requestedByName: a.string(),
  action: a.string().required(),
  payload: a.json().required(),
  reason: a.string(),
  status: a.enum(['PENDING', 'APPROVED', 'REJECTED', 'EXPIRED', 'USED']),
  decidedById: a.id(),
  decidedAt: a.datetime(),
  expiresAt: a.datetime(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("status").sortKeys(["createdAt"]).queryField("approvalsByStatus"),
  index("requestedById").sortKeys(["createdAt"]).queryField("approvalsByRequester"),
]).authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

export const ExceptionCase = a.model({
  kind: a.enum(['ACCOUNT_TAKEOVER', 'IDENTITY_LIVENESS_FAILED', 'PAYOUT_FAILED', 'CHARGEBACK', 'DUPLICATE_ACCOUNT', 'NAME_MISMATCH', 'COURIER_LOST', 'DELIVERY_BOOKING', 'COURIER_WALLET_LOW', 'LATE_CLAIM', 'SILENT_BUYER', 'LIMIT_BREACH', 'SUSPICIOUS_LINK', 'INSIDER_RISK', 'CANCEL_REVIEW', 'RETURN_REVIEW', 'UNAUTHORISED_CANCEL', 'FEE_RECOVERY', 'DATA_EXPORT', 'USER_REPORT', 'OTHER']),
  severity: a.enum(['LOW', 'MEDIUM', 'HIGH']),
  status: a.enum(['OPEN', 'IN_PROGRESS', 'RESOLVED']),
  userId: a.id(),
  agreementId: a.id(),
  summary: a.string().required(),
  suggestedAction: a.string(),
  assigneeId: a.id(),
  resolution: a.string(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("status").sortKeys(["createdAt"]).queryField("exceptionsByStatus"),
]).authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

/**
 * WhatsApp selling emergency switches (shared/ops-switches.ts). One row per switch; no row means on. Written only by
 * admin-action (super admin, audited); read by the functions that obey them.
 */
export const OpsSwitch = a.model({
  id: a.id().required(),            // AI_REPLIES | CAMPAIGNS | VOICE | NEW_PAYMENTS
  enabled: a.boolean().required(),
  reason: a.string(),
  updatedById: a.id(),
  updatedByName: a.string(),
  updatedAt: a.datetime(),
}).identifier(['id']).authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);

export const AdminResult = a.customType({
  ok: a.boolean().required(),
  message: a.string(),
  pendingApprovalId: a.id(),        // set when the action needs a second admin
  data: a.json(),
});
