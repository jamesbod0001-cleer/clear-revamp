import { LambdaClient, InvokeCommand } from '@aws-sdk/client-lambda';
import { returnChargeReference, returnInfo } from '../shared/return-shipping';
import { commitVerifiedIdentity } from '../shared/identity-commit';
import { moneyUpdate } from '../shared/payment-settlement';
import { kindOf, moveShipment, canMove, isActive } from '../shared/delivery-rules';
import { isContactClaim } from '../shared/contact-claims';
import { unspendSellerPayment } from '../shared/delivery-seller-payment';
import { releaseTopUp } from '../shared/delivery-topup';
import { recordDeliveryCharge, CHARGE_LABELS, type ChargeKind } from '../shared/delivery-charges';
import { bookingNoShowReason, bookingNoShowAward } from '../shared/booking-no-show';
import { moveAfterDispute, restoredDisputeHold } from '../shared/dispute-holds';
import { createCustomerCase } from '../shared/customer-journey';
import { updateAgreementIfStatus, updateAgreementIf } from '../shared/conditional-update';
import { courierByName } from '../shared/providers/courier-provider';
import { WhatsAppSupportStore } from '../shared/whatsapp-support-store';
import { assessRiskCase, labelRiskOutcome, reviewRiskLabel } from '../shared/risk-learning';
import { listAll } from '../shared/list-all';
import { failedPayoutCount, payoutWaiting, findSellerPayoutAccount } from '../shared/payout-hold';
import { newBankWaitFor, recordHoldRelease, holdReleased, onlyBank, holdForNewBank } from '../shared/new-bank-hold';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import { GetObjectCommand, PutObjectCommand, S3Client } from '@aws-sdk/client-s3';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { CognitoIdentityProviderClient, ListUsersCommand, AdminCreateUserCommand, AdminAddUserToGroupCommand, AdminRemoveUserFromGroupCommand, AdminUserGlobalSignOutCommand, AdminGetUserCommand, AdminDisableUserCommand, AdminEnableUserCommand, AdminResetUserPasswordCommand, AdminSetUserMFAPreferenceCommand } from '@aws-sdk/client-cognito-identity-provider';
import { Logger } from '@aws-lambda-powertools/logger';
import { env } from '$amplify/env/admin-action';
import type { Schema } from '../../data/resource';
import { caller, fail } from '../shared/auth.utils';
import { insuranceClaimProblem, queueInsurancePayout } from '../shared/insurance-payout';
import { can, roleOf, DUAL_APPROVAL, ROLE_PERMISSIONS, ROLES, roleGrantProblem, permissionOverrideProblem, staffActionProblem, type Permission, type Role } from '../shared/admin-permissions';
import { appendDeliveryEvent } from '../shared/proof-chain';
import { createActivityRecord } from '../shared/activity.utils';
import { decidePayCode } from '../shared/pay-code-review';
import { promoteToNin } from '../shared/kyc.utils';
import { personClaimId, personVariantClaimId } from '../shared/identity-policy';
import { finalizeCancel, agreedCancelReason, isAgreedCancelInReview, closeAgreedCancelReview } from '../shared/cancel';
import { moveAgreement } from '../shared/agreement-state';
import { samePayload, useApproval } from '../shared/approvals';
import { writeStaffAudit } from '../shared/admin-audit';
import { refreshTrust, recordLostDispute } from '../shared/trust';
import { requireReleaseAuthentication } from '../shared/release-auth';
import { staffSecurity, enforceLinkedAccount, sourceIp, offShift, ipAllowed, JIT_PERMISSIONS, staffSessionKey, parseJson, validTimeZone } from '../shared/staff-security';
import { createHash, randomUUID } from 'node:crypto';
import { RULES } from '../shared/rules';
import { cleanNotice, noticeIsLive } from '../shared/service-notice';
import { cleanCustomerName, nameIsVerified } from '../shared/customer-name';
import { bulkRequest, bulkNeedsSecondAdmin } from '../shared/identity-integrity';
import { innerDecision } from '../shared/wa-exceptions';
import { setOpsSwitch } from '../shared/ops-switches';
import { pauseBoost, resumeBoost, endPriceDrop, endPromo } from '../shared/store-oversight';

const logger = new Logger({ serviceName: 'admin-action' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();
const cognito = new CognitoIdentityProviderClient({});
const POOL = () => process.env.USER_POOL_ID!;
/** Cognito usernames ≠ sub in this pool (phone/email are aliases), so resolve by sub before admin calls. */
async function uname(sub: string) {
  const r = await cognito.send(new ListUsersCommand({ UserPoolId: POOL(), Filter: `sub = "${sub}"`, Limit: 1 }));
  const u = r.Users?.[0]?.Username;
  if (!u) fail('COGNITO_USER_NOT_FOUND');
  return u!;
}
/** Customer-account fixes must never reach a staff login (a support agent resetting an admin's password or MFA). */
async function customerOnly(id: unknown) {
  if (typeof id !== 'string' || !/^[a-zA-Z0-9:_-]{1,128}$/.test(id)) fail('INVALID', 'Choose a customer.');
  if ((await client.models.StaffMember.get({ id })).data) fail('FORBIDDEN', 'Staff accounts are managed in Team, not from a customer page.');
  return id as string;
}
const RESTRICTED = ['FROZEN', 'SUSPENDED', 'CLOSED'];
const KYB_WAITING = ['SUBMITTED', 'UNDER_REVIEW'];
const OVERRIDABLE: string[] = ROLE_PERMISSIONS.SUPER_ADMIN;

type Ctx = { sub: string; name: string; role: Role; overrides: any; permanent: any; staff: any; event: any; ip?: string; p: any; reason?: string | null; policy?: any };
// permFor: when the permission depends on the request (waCase.decide carries out another action, which decides it).
// check: refusals that must come before a second admin is asked (run repeats it when the approved request is carried out).
type Def = { perm: Permission; permFor?: (p: any) => Permission; sensitive?: boolean; check?: (c: Ctx) => Promise<unknown>; run: (c: Ctx) => Promise<{ message: string; data?: any; target?: [string, string]; before?: any; after?: any; pendingApprovalId?: string }> };
const MONEY_ACTIONS = new Set(['delivery.insurancePayout', 'delivery.charge', 'delivery.close', 'delivery.retryReturn', 'dispute.decide', 'refund.issue', 'refund.retryReleased', 'cancel.approve', 'fee.waive', 'debt.writeOff', 'payout.retry', 'payout.changeDestination', 'payout.acceptName', 'release.unblock', 'dataExport.fulfil', 'waCase.decide']);

/**
 * adminAction(action, payload, reason). Every call: role check → audit row (refused if it can't be written) →
 * (four-eyes if required) → run → audit row with the result. Reason is mandatory for sensitive actions.
 */
const SUSPEND_DAYS = 30;
const SUSPEND_CATEGORIES = ['Fraud suspicion', 'AML flag', 'Repeated disputes', 'User request', 'Other'];

/** Hourly (EventBridge, see backend.ts). Re-enables accounts whose 30-day suspension has run out. */
async function expireSuspensions() {
  const now = new Date().toISOString();
  const suspended = await listAll<any>(nextToken => client.models.User.list({ filter: { accountStatus: { eq: 'SUSPENDED' } }, limit: 500, nextToken }));
  let restored = 0, failed = 0;
  for (const u of suspended) {
    if (!u.suspendedUntil || u.suspendedUntil > now) continue;
    // One account that cannot be restored must not stop the others; it is retried on the next hourly run.
    try {
      await cognito.send(new AdminEnableUserCommand({ UserPoolId: POOL(), Username: await uname(u.id) }));
      await client.models.User.update({ id: u.id, accountStatus: 'ACTIVE', suspendedUntil: null, suspendCategory: null, suspendReason: null });
      restored++;
    } catch (error) {
      failed++;
      logger.error('SUSPENSION_EXPIRY_FAILED', { userId: u.id, error });
    }
  }
  return { restored, failed };
}

export const handler: Schema['adminAction']['functionHandler'] = async (event) => {
  if ((event as any)?.mode === 'expireSuspensions') return JSON.stringify(await expireSuspensions()) as any;
  const { sub, groups } = caller(event);
  const role = roleOf(groups);
  const { data: me } = await client.models.StaffMember.get({ id: sub });
  if (!role || !me || me.status !== 'ACTIVE') fail('FORBIDDEN', 'Staff account inactive.');
  await requireTotp(sub);
  let { action, reason } = event.arguments;
  let p = typeof event.arguments.payload === 'string' ? JSON.parse(event.arguments.payload) : (event.arguments.payload ?? {});
  if (action === 'approval.execute') {
    const { data: ap } = await client.models.ApprovalRequest.get({ id: p.id });
    if (!ap || ap.requestedById !== sub || ap.status !== 'APPROVED' || ap.expiresAt! <= new Date().toISOString()) fail('NOT_APPROVED', ap && ap.requestedById === sub && ap.status === 'APPROVED' ? 'This approval has expired. Send the request again.' : 'This request is not approved, or it has already been carried out.');
    action = ap.action; reason = reason || ap.reason;
    p = { ...parseJson(ap.payload), approvalId: ap.id };
  }
  const def = ACTIONS[action];
  if (!def) fail('UNKNOWN_ACTION');
  const security = await staffSecurity(client, event, me, role);
  const { overrides, permanent, policy } = security;
  if (!can(role, def.permFor?.(p) ?? def.perm, overrides)) {
    // Refused attempts are part of the trail: probing for access must be visible.
    await writeStaffAudit(client, { actorId: sub, actorName: me.name, action: `denied:${String(action).slice(0, 80)}`, reason: 'Role does not hold this permission', sensitive: true, ip: sourceIp(event), createdAt: new Date().toISOString() });
    fail('FORBIDDEN', `Your role (${role}) can’t ${action}.`);
  }
  if (def.sensitive && !reason?.trim()) fail('REASON_REQUIRED', 'Add a reason — sensitive actions are audited.');
  const ctx: Ctx = { sub, name: me.name, role, overrides, permanent, staff: me, event, ip: sourceIp(event), p, reason, policy };
  if (def.sensitive && policy.blockLinkedAccounts) await enforceLinkedAccount(client, me, action, p);
  if (MONEY_ACTIONS.has(action) && policy.requireMoneyReauth) {
    const { data: elevated } = await client.models.StaffElevation.get({ id: staffSessionKey(event) });
    if (!elevated || elevated.staffId !== sub || !Number.isFinite(Date.parse(elevated.expiresAt)) || Date.parse(elevated.expiresAt) <= Date.now()) fail('REAUTH_REQUIRED', 'Confirm your password and authenticator code in Access & security.');
  }
  const outsideShift = offShift(me.shift, new Date(), me.timeZone);
  // Every action changes something (money, roles, account status, a reply sent...). It is written to the audit log
  // before anything is done, and refused if that fails, so no change can leave no trace.
  await writeStaffAudit(client, { actorId: sub, actorName: me.name, action: `attempt:${action}`, reason, sensitive: !!def.sensitive, ip: ctx.ip, offShift: outsideShift, createdAt: new Date().toISOString() }, { required: true });
  if (def.check) await def.check(ctx);
  if (def.sensitive) {
    if (outsideShift && policy.alertOffShift) await client.models.ExceptionCase.create({ kind: 'INSIDER_RISK', severity: 'HIGH', status: 'OPEN', userId: sub, summary: `Sensitive staff action outside shift: ${action}`, suggestedAction: 'Review the staff audit log and confirm this access was expected.', createdAt: new Date().toISOString() });
  }

  // Refund limit per staff member
  if (LIMITED_ACTIONS.has(action)) {
    // The amount comes from the record this action will move, never from an id the caller chose separately.
    const amount = await limitedAmount(action, p);
    // No limit on file means no authority, except for a super admin.
    const limit = role === 'SUPER_ADMIN' ? me.refundLimit : (me.refundLimit ?? 0);
    if (amount != null && limit != null && amount > limit && !p.approvalId) return queueApproval(ctx, action, p, `Amount ₦${amount.toLocaleString()} is above your ₦${limit.toLocaleString()} limit`);
  }
  // Only a super admin may add staff alone (the first team member has nobody to approve them).
  // A name that came from an ID check decides who can be paid: changing it takes two people. A typed name does not.
  const verifiedName = action === 'user.changeName' && typeof p.userId === 'string' && nameIsVerified((await client.models.User.get({ id: p.userId })).data);
  const verification = action === 'kyc.approve' ? await get(client.models.IdentityVerification, p.id) : null;
  const personIds = [verification?.personHash && personClaimId(verification.personHash),
    verification?.personVariantHash && personVariantClaimId(verification.personVariantHash)].filter(Boolean) as string[];
  const personOwners = await Promise.all(personIds.map(id => client.models.IdentityClaim.get({ id })));
  if (personOwners.some(owner => owner.errors?.length)) fail('IDENTITY_CHECK_UNAVAILABLE', 'Could not check for another account. Try again.');
  const duplicateIdentity = verification && (verification.possibleDuplicateOf ||
    personOwners.some(owner => owner.data && owner.data.userId !== verification.userId));
  // A decision on several cases needs a second admin whenever the same decision on one case does.
  const bulkNeedsApproval = action === 'identity.bulk' && bulkNeedsSecondAdmin(p);
  const needsSecondAdmin = duplicateIdentity || DUAL_APPROVAL.has(action) || bulkNeedsApproval || (action === 'staff.invite' && role !== 'SUPER_ADMIN') || verifiedName;
  const reinstatement = action === 'staff.suspend' && p.suspend === false;
  // Suspending a super admin takes a second real super admin (approval.decide): otherwise one of them could lock out
  // every other, and nobody would be left to approve a reinstatement.
  const superAdminTarget = action === 'staff.suspend' && typeof p.staffId === 'string' && p.staffId !== ''
    && (await client.models.StaffMember.get({ id: p.staffId })).data?.role === 'SUPER_ADMIN';
  if ((needsSecondAdmin || reinstatement || superAdminTarget) && !p.approvalId) return queueApproval(ctx, action, p, 'Requires a second admin');
  if (p.approvalId) {
    const { data: ap } = await client.models.ApprovalRequest.get({ id: p.approvalId });
    if (!ap || ap.status !== 'APPROVED' || ap.action !== action || ap.requestedById !== sub) fail('NOT_APPROVED', 'This approval is not valid for you.');
    if (ap!.expiresAt && ap!.expiresAt < new Date().toISOString()) fail('APPROVAL_EXPIRED', 'This approval has expired.');
    // Approval covers exactly what was reviewed, and can only be used once.
    if (!samePayload(ap!.payload, p)) fail('NOT_APPROVED', 'This approval was for a different request.');
    if (!(await useApproval(client, ap!.id))) fail('NOT_APPROVED', 'This approval has already been used.');
  }

  const out = await def.run(ctx);
  // The action is done and cannot be undone here. The attempt row above records it; if this one fails, the alarm on
  // ADMIN_AUDIT_WRITE_FAILED stands in for the result.
  await writeStaffAudit(client, { actorId: sub, actorName: me.name, action, targetType: out.target?.[0], targetId: out.target?.[1], before: JSON.stringify(out.before ?? null), after: JSON.stringify(out.after ?? null), reason, sensitive: !!def.sensitive, createdAt: new Date().toISOString() });
  logger.info('admin action', { action, sub, target: out.target });
  return { ok: !out.pendingApprovalId, message: out.message, pendingApprovalId: out.pendingApprovalId, data: JSON.stringify(out.data ?? null) };
};

async function queueApproval(c: Ctx, action: string, payload: any, why: string) {
  const { data, errors } = await client.models.ApprovalRequest.create({ requestedById: c.sub, requestedByName: c.name, action, payload: JSON.stringify(payload), reason: c.reason ?? why, status: 'PENDING', expiresAt: new Date(Date.now() + 24 * 3_600_000).toISOString(), createdAt: new Date().toISOString() });
  if (errors?.length || !data) fail('APPROVAL_FAILED', 'The request for a second admin could not be saved. Try again.');
  // The request itself is on file (who asked, for what, and why) and changes nothing until it is approved and run.
  await writeStaffAudit(client, { actorId: c.sub, actorName: c.name, action: `approval.request:${action}`, targetType: 'ApprovalRequest', targetId: data!.id, reason: why, sensitive: true, createdAt: new Date().toISOString() });
  return { ok: false, message: `${why}. Sent for approval.`, pendingApprovalId: data!.id };
}

const get = async (model: any, id: string) => { const { data } = await model.get({ id }); if (!data) fail('NOT_FOUND'); return data; };

const totpChecked = new Map<string, number>();

/** Staff must have an authenticator app enrolled. Checked at most every 5 minutes per person. */
async function requireTotp(sub: string) {
  if ((totpChecked.get(sub) ?? 0) > Date.now()) return;
  const user = await cognito.send(new AdminGetUserCommand({ UserPoolId: POOL(), Username: await uname(sub) }));
  if (!user.UserMFASettingList?.includes('SOFTWARE_TOKEN_MFA')) fail('MFA_REQUIRED', 'Set up an authenticator app before using staff tools.');
  totpChecked.set(sub, Date.now() + 300_000);
}

const notSelf = (c: Ctx, id: string) => { if (id === c.sub) fail('SELF_CHANGE', 'Ask another admin to change your own access.'); };
/** Actions one staff member takes on another, besides role and permission changes: held to staffActionProblem. */
const STAFF_ACTIONS = new Set(['staff.update', 'staff.suspend', 'staff.deactivate', 'staff.linkCustomer']);
/**
 * Why `actor` may not make (or approve) this team change, or null. Role changes and invites: roleGrantProblem;
 * permission overrides: permissionOverrideProblem; suspending, deactivating and the rest of STAFF_ACTIONS:
 * staffActionProblem (shared/admin-permissions.ts). Other actions: null.
 */
async function teamChangeProblem(actor: { role: Role; permanent: any }, action: string, p: any): Promise<string | null> {
  if (action === 'staff.invite') return roleGrantProblem(actor, 'team.manage', p?.role);
  if (action !== 'staff.role.change' && action !== 'staff.permission.override' && !STAFF_ACTIONS.has(action)) return null;
  const { data: target } = await client.models.StaffMember.get({ id: String(p?.staffId ?? '') });
  if (!target) return 'Choose a team member.';
  if (STAFF_ACTIONS.has(action)) return staffActionProblem(actor, target.role);
  return action === 'staff.role.change' ? roleGrantProblem(actor, 'role.change', p.role, target.role)
    : permissionOverrideProblem(actor, target.role, p.permission, p.value);
}
/**
 * The requester's side of a STAFF_ACTIONS action, before a second admin is asked and again when it is carried out:
 * never on yourself, and only on someone you outrank. Returns the staff member acted on.
 */
async function checkStaffAction(c: Ctx, action: string) {
  if (typeof c.p.staffId !== 'string' || !c.p.staffId) fail('INVALID', 'Choose a team member.');
  notSelf(c, c.p.staffId);
  const problem = await teamChangeProblem({ role: c.role, permanent: c.permanent }, action, c.p);
  if (problem) fail('FORBIDDEN', problem);
  return get(client.models.StaffMember, c.p.staffId);
}
/** The requester's side of a team change, before a second admin is asked and again when it is carried out. */
async function checkTeamChange(c: Ctx, action: 'staff.invite' | 'staff.role.change' | 'staff.permission.override') {
  if (action === 'staff.invite') {
    if (!ROLES.includes(c.p.role)) fail('INVALID_ROLE');
  } else {
    notSelf(c, c.p.staffId);
    if (action === 'staff.role.change' && !ROLES.includes(c.p.role)) fail('INVALID_ROLE');
    if (action === 'staff.permission.override') {
      if (!OVERRIDABLE.includes(c.p.permission)) fail('INVALID', 'Choose a permission.');
      if (c.p.value != null && typeof c.p.value !== 'boolean') fail('INVALID', 'Choose give, take away or follow the role.');
    }
  }
  const problem = await teamChangeProblem({ role: c.role, permanent: c.permanent }, action, c.p);
  if (problem) fail('FORBIDDEN', problem);
  return action === 'staff.invite' ? null as any : get(client.models.StaffMember, c.p.staffId);
}
const validLimit = (value: unknown) => typeof value === 'number' && Number.isFinite(value) && value >= 0 && value <= 1_000_000_000;

/** Actions held to the staff member's own money limit. */
// waCase.decide: its amount is the case's deal (p.agreementId, which the action checks is the case's own deal).
const LIMITED_ACTIONS = new Set(['dispute.decide', 'refund.issue', 'refund.retryReleased', 'cancel.approve', 'release.unblock', 'fee.waive', 'debt.writeOff', 'waCase.decide']);
async function limitedAmount(action: string, p: any): Promise<number | null> {
  if (action === 'refund.retryReleased') return typeof p.refundId === 'string'
    ? (await client.models.Refund.get({ id: p.refundId })).data?.amount ?? null : null;
  if (action === 'fee.waive' || action === 'debt.writeOff') return typeof p.id === 'string' ? ((await client.models.FeeRecovery.get({ id: p.id })).data?.amount ?? null) : null;
  const agreementId = action === 'dispute.decide'
    ? (typeof p.disputeId === 'string' ? (await client.models.Dispute.get({ id: p.disputeId })).data?.agreementId : null)
    : p.agreementId;
  if (typeof agreementId !== 'string' || !agreementId) return null;
  return (await client.models.Agreement.get({ id: agreementId })).data?.amount ?? null;
}

/** A shared helper's CODE|message error, passed on as the console's error. */
async function attempt<T>(run: () => Promise<T>): Promise<T> {
  try { return await run(); } catch (e: any) {
    const text = String(e?.message ?? '');
    if (/^[A-Z_]+\|/.test(text)) { const [code, ...rest] = text.split('|'); fail(code, rest.join('|')); }
    throw e;
  }
}
const WA_DECISION_ACTIONS = ['dispute.decide', 'refund.issue', 'release.unblock'];
const DECISION_WORDS: Record<string, string> = { REFUND_BUYER: 'Full refund to buyer', RELEASE_TO_SELLER: 'Release to seller', SPLIT: 'Split the money' };

const ACTIONS: Record<string, Def> = {
  /**
   * A money decision on a WhatsApp sales case (console › WhatsApp sales › Exceptions). Always a second admin
   * (DUAL_APPROVAL), money re-confirmation (MONEY_ACTIONS) and the staff member's money limit (LIMITED_ACTIONS). It
   * carries out the console's own action for the deal's state (dispute decision, refund, or release of a hold), with
   * that action's permission and checks, then resolves the case.
   */
  'waCase.decide': { perm: 'dispute.decide', permFor: p => (WA_DECISION_ACTIONS.includes(p?.action) ? ACTIONS[p.action].perm : 'dispute.decide'), sensitive: true, run: async c => {
    const ex = await get(client.models.ExceptionCase, c.p.caseId);
    if (ex.status === 'RESOLVED') fail('ALREADY_RESOLVED', 'This case is already resolved.');
    if (!ex.agreementId || ex.agreementId !== c.p.agreementId) fail('CHANGED', 'This case is not about that deal. Reload the case.');
    const a = await get(client.models.Agreement, ex.agreementId);
    const d = a.activeDisputeId ? (await client.models.Dispute.get({ id: a.activeDisputeId })).data : null;
    const inner = await attempt(async () => innerDecision(c.p, a, d));
    if (inner.action !== c.p.action) fail('CHANGED', 'The deal changed since this decision was asked for. Reload the case and ask again.');
    if (!can(c.role, ACTIONS[inner.action].perm, c.overrides)) fail('FORBIDDEN', `Your role (${c.role}) can’t ${inner.action}.`);
    const out = await ACTIONS[inner.action].run({ ...c, p: inner.payload });
    const words = DECISION_WORDS[c.p.decision] ?? c.p.decision;
    await client.models.ExceptionCase.update({ id: ex.id, status: 'RESOLVED', assigneeId: ex.assigneeId ?? c.sub,
      resolution: `${words}${c.p.decision === 'SPLIT' ? ` (${c.p.splitPercentToSeller}% to the seller)` : ''}, approved by a second admin. ${c.reason ?? ''}`.trim().slice(0, 1000) });
    return { message: `${out.message} The case is resolved.`, target: ['ExceptionCase', ex.id],
      before: { caseStatus: ex.status, dealStatus: a.status }, after: { decision: c.p.decision, action: inner.action, ...(out.after ?? {}) } };
  } },
  /** WhatsApp selling emergency switches. Super admin only; each switch alone, audited with a reason. */
  'opsSwitch.set': { perm: 'team.manage', sensitive: true, run: async c => {
    if (c.role !== 'SUPER_ADMIN' || !can(c.role, 'team.manage', c.permanent)) fail('FORBIDDEN', 'Only a super admin can change an emergency switch.');
    const r = await attempt(() => setOpsSwitch(client, c.p.key, c.p.enabled, { id: c.sub, name: c.name }, String(c.reason ?? '')));
    return { message: `${c.p.enabled ? 'Turned on' : 'Turned off'}. Every WhatsApp chat follows it within a minute.`, target: ['OpsSwitch', String(c.p.key)], before: { enabled: r.before }, after: { enabled: r.after } };
  } },
  // ----- sellers & stores oversight -----
  'boost.pause': { perm: 'account.actions', sensitive: true, run: async c => {
    const { boost, listing } = await attempt(() => pauseBoost(client, String(c.p.id ?? ''), c.sub));
    await createActivityRecord(client, boost.ownerId, 'AGREEMENT', 'Cleer paused your boost', `Your boost on “${listing.title}” is paused while Cleer checks it, so it does not show as Sponsored. Contact Cleer support if you have questions.`, boost.ownerId).catch(() => undefined);
    return { message: 'Boost paused. The product no longer shows as Sponsored.', target: ['ListingBoost', boost.id], before: { paused: false }, after: { paused: true } };
  } },
  'boost.resume': { perm: 'account.actions', sensitive: true, run: async c => {
    const { boost, listing } = await attempt(() => resumeBoost(client, String(c.p.id ?? '')));
    await createActivityRecord(client, boost.ownerId, 'AGREEMENT', 'Your boost is back on', `Your boost on “${listing.title}” shows as Sponsored again until it ends.`, boost.ownerId).catch(() => undefined);
    return { message: 'Boost resumed until its original end.', target: ['ListingBoost', boost.id], before: { paused: true }, after: { paused: false } };
  } },
  'priceDrop.end': { perm: 'account.actions', sensitive: true, run: async c => {
    const l = await attempt(() => endPriceDrop(client, String(c.p.listingId ?? '')));
    const warn = c.p.warn === true;
    await createActivityRecord(client, l.ownerId, 'AGREEMENT', warn ? 'Cleer ended your price drop: a warning' : 'Cleer ended your price drop',
      warn ? `The price drop on “${l.title}” was ended because the discount did not look real. Raising a price before a drop is not allowed; doing it again can close your shop.`
        : `The price drop on “${l.title}” was ended by Cleer. The regular price applies to new orders.`, l.ownerId).catch(() => undefined);
    return { message: warn ? 'Price drop ended and the seller warned.' : 'Price drop ended.', target: ['Listing', l.id], before: { dropPrice: l.priceDropAmount, endsAt: l.priceDropEndsAt }, after: { dropPrice: null, warned: warn } };
  } },
  'priceDrop.warn': { perm: 'account.actions', sensitive: true, run: async c => {
    const l = await get(client.models.Listing, String(c.p.listingId ?? ''));
    await createActivityRecord(client, l.ownerId, 'AGREEMENT', 'A warning from Cleer about a price drop', `Cleer checked the price drop on “${l.title}”. A discount must be off a price you really charged: raising a price before a drop is not allowed, and doing it again can close your shop.`, l.ownerId);
    return { message: 'Seller warned. The price drop stays on.', target: ['Listing', l.id], after: { warned: true } };
  } },
  'promo.end': { perm: 'account.actions', sensitive: true, run: async c => {
    const promo = await attempt(() => endPromo(client, String(c.p.storefrontId ?? '')));
    await createActivityRecord(client, promo.ownerId, 'AGREEMENT', 'Cleer ended your promo code', `Your code ${promo.code} was ended by Cleer and no longer works at checkout. You can make a new code in your shop.`, promo.ownerId).catch(() => undefined);
    return { message: `${promo.code} ended. Checkout no longer accepts it.`, target: ['StorePromo', promo.storefrontId], before: { endsAt: promo.endsAt ?? null, uses: promo.uses ?? 0 }, after: { ended: true } };
  } },
  'vendorAi.operate': { perm: 'team.manage', sensitive: true, run: async c => {
    if (c.role !== 'SUPER_ADMIN' || !can(c.role, 'team.manage', c.permanent)) fail('FORBIDDEN');
    const op = c.p.operation;
    if (!['monitor','inspect','activate','pause','approve','switch','campaignMetrics'].includes(op)) fail('INVALID_OPERATION');
    const target = process.env.VENDOR_AI_FUNCTION;
    if (!target) fail('VENDOR_AI_DISABLED');
    const result = await new LambdaClient({}).send(new InvokeCommand({ FunctionName: target, InvocationType: 'RequestResponse',
      Payload: Buffer.from(JSON.stringify({mode:'vendor-ai-operator',action:op,payload:{
        ownerId:c.p.ownerId,id:c.p.id,enabled:c.p.enabled,reason:c.reason,
      }})) }));
    if (result.FunctionError || !result.Payload) fail('VENDOR_AI_OPERATION_FAILED','The operation could not be confirmed. Refresh its status before trying again.');
    const data = JSON.parse(Buffer.from(result.Payload).toString('utf8'));
    return {message:'Vendor assistant operation completed.',data,target:['VendorAI',String(c.p.ownerId??'global')],after:{operation:op,campaignId:c.p.id??null}};
  } },
  // Pay codes (console → Pay codes): approve, ask for a new live photo, or reject and flag.
  'payCode.decide': { perm: 'risk.manage', sensitive: true, run: async c => {
    const r = await decidePayCode(client, { id: c.sub, name: c.name }, c.p,
      (userId, heading, text, linkId) => createActivityRecord(client, userId, 'PAYMENT', heading, text, linkId));
    if (c.p.decision === 'REJECT') {
      await client.models.ExceptionCase.create({ kind: 'SUSPICIOUS_LINK', severity: 'HIGH', status: 'OPEN', userId: r.ownerId, summary: 'Pay code rejected after staff review.', suggestedAction: 'Check the seller’s other links and reports.', createdAt: new Date().toISOString() } as any);
    }
    return { message: c.p.decision === 'APPROVE' ? 'Pay code approved. It is live.' : c.p.decision === 'NEW_PHOTO' ? 'The seller has been asked for a new live photo.' : 'Pay code rejected and flagged for risk.', target: ['PaymentLink', String(c.p.linkId)], before: r.before, after: r.after };
  } },
  'risk.assess': { perm: 'risk.manage', sensitive: true, run: async c => {
    const data = await assessRiskCase(client, c.p.exceptionId);
    return { message: 'Shadow assessment recorded. No account or payment action was taken.', data, target: ['RiskAssessment', data.id] };
  } },
  'risk.label': { perm: 'risk.manage', sensitive: true, run: async c => {
    const data = await labelRiskOutcome(client, c.sub, c.p, c.staff.customerUserId);
    return { message: 'Outcome recorded. Independent review is required before dataset use.', data, target: ['RiskLabel', data.id] };
  } },
  'risk.reviewLabel': { perm: 'risk.manage', sensitive: true, run: async c => {
    const data = await reviewRiskLabel(client, c.sub, c.p, c.staff.customerUserId);
    return { message: 'Independent label review recorded. No model was trained.', data, target: ['RiskLabelReview', data.id] };
  } },
  'session.elevate': { perm: 'access.request', run: async c => {
    await requireReleaseAuthentication(c.sub, c.p.password, c.p.totp, cognito, true);
    const input = { id: staffSessionKey(c.event), staffId: c.sub, expiresAt: new Date(Date.now() + 15 * 60_000).toISOString() };
    const existing = await client.models.StaffElevation.get({ id: input.id });
    const written = existing.data ? await client.models.StaffElevation.update(input) : await client.models.StaffElevation.create(input);
    if (written.errors?.length) fail('SECURITY_UNAVAILABLE');
    return { message: 'Identity confirmed for 15 minutes.', data: { expiresAt: input.expiresAt } };
  } },
  'session.registerDevice': { perm: 'access.request', run: async c => {
    if (!/^[a-f0-9]{64}$/.test(c.p.installationId ?? '')) fail('INVALID_DEVICE');
    await client.models.StaffMember.update({ id: c.sub, deviceInstallationHash: createHash('sha256').update(`device:${c.p.installationId}`).digest('hex') });
    return { message: 'Device registered.' };
  } },
  'access.request': { perm: 'access.request', sensitive: true, run: async c => {
    if (!JIT_PERMISSIONS.includes(c.p.permission) || ![15, 30, 60].includes(c.p.minutes)) fail('INVALID_ACCESS_REQUEST');
    if (c.permanent[c.p.permission] === false) fail('EXPLICITLY_DENIED');
    if (can(c.role, c.p.permission, c.permanent)) fail('ALREADY_ALLOWED', 'You already have this permission.');
    return queueApproval(c, 'access.grant', { permission: c.p.permission, minutes: c.p.minutes }, 'Temporary access requires a second authorized admin');
  } },
  'access.revoke': { perm: 'access.request', sensitive: true, run: async c => {
    const grant = await get(client.models.StaffAccessGrant, c.p.id);
    // Someone else's temporary access is ended only by a person who outranks them (staffActionProblem).
    if (grant.staffId !== c.sub) {
      const holder = await get(client.models.StaffMember, grant.staffId);
      const problem = staffActionProblem({ role: c.role, permanent: c.permanent }, holder.role);
      if (problem) fail('FORBIDDEN', problem);
    }
    await client.models.StaffAccessGrant.update({ id: grant.id, status: 'REVOKED' });
    return { message: 'Access revoked.', target: ['StaffAccessGrant', grant.id] };
  } },
  'security.configure': { perm: 'team.manage', sensitive: true, run: async c => {
    if (c.role !== 'SUPER_ADMIN') fail('FORBIDDEN');
    const { officeOnly, allowedCidrs, blockLinkedAccounts, alertOffShift, requireMoneyReauth } = c.p;
    if (![officeOnly, blockLinkedAccounts, alertOffShift, requireMoneyReauth].every(v => typeof v === 'boolean') || !Array.isArray(allowedCidrs) || allowedCidrs.length > 50) fail('INVALID_POLICY');
    if (officeOnly && !ipAllowed(c.ip, allowedCidrs)) fail('WOULD_LOCK_OUT', 'The approved networks must include your current office/VPN address.');
    const input = { id: 'default', officeOnly, allowedCidrs, blockLinkedAccounts, alertOffShift, requireMoneyReauth };
    const old = await client.models.StaffSecurityPolicy.get({ id: 'default' });
    const result = old.data ? await client.models.StaffSecurityPolicy.update(input) : await client.models.StaffSecurityPolicy.create(input);
    if (result.errors?.length || !result.data) fail('SECURITY_UNAVAILABLE');
    return { message: 'Security policy updated.', target: ['StaffSecurityPolicy', 'default'] };
  } },
  'staff.linkCustomer': { perm: 'account.actions', sensitive: true, check: c => checkStaffAction(c, 'staff.linkCustomer'), run: async c => {
    await checkStaffAction(c, 'staff.linkCustomer');
    await get(client.models.User, c.p.userId);
    await client.models.StaffMember.update({ id: c.p.staffId, customerUserId: c.p.userId });
    return { message: 'Employee customer account linked.', target: ['StaffMember', c.p.staffId] };
  } },
  // ----- approvals -----
  'approval.decide': { perm: 'team.manage', sensitive: true, run: async (c) => {
    if (typeof c.p.approve !== 'boolean') fail('INVALID_DECISION');
    const ap = await get(client.models.ApprovalRequest, c.p.id);
    if (ap.requestedById === c.sub) fail('SELF_APPROVAL', 'A different admin must approve this.');
    const asked = parseJson(ap.payload);
    // Nobody decides a request about their own access, role or account: not even to turn it down.
    if (typeof asked?.staffId === 'string' && asked.staffId === c.sub) fail('SELF_CHANGE', 'Another admin must decide a request about you.');
    if (ap.status !== 'PENDING' || !Number.isFinite(Date.parse(ap.expiresAt)) || Date.parse(ap.expiresAt) <= Date.now()) fail('NOT_PENDING', ap.status === 'PENDING' ? 'This request has expired. The person who asked must send it again.' : 'This request has already been decided.');
    if (c.p.approve) {
      if (ap.action === 'security.configure' && c.role !== 'SUPER_ADMIN') fail('FORBIDDEN');
      const requested = parseJson(ap.payload);
      const needed = ap.action === 'access.grant' ? requested.permission : (ACTIONS[ap.action]?.permFor?.(requested) ?? ACTIONS[ap.action]?.perm);
      if (!needed || !can(c.role, needed, c.permanent)) fail('FORBIDDEN', 'You cannot approve access or actions you do not permanently hold.');
      // Approving a role or permission change takes the same standing as making it: two people with rights from an
      // override can't together reach a role neither could give alone.
      const teamProblem = await teamChangeProblem({ role: c.role, permanent: c.permanent }, ap.action, requested);
      if (teamProblem) fail('FORBIDDEN', teamProblem);
      if (LIMITED_ACTIONS.has(ap.action) && c.role !== 'SUPER_ADMIN') {
        const amount = await limitedAmount(ap.action, requested);
        if (amount != null && amount > (c.staff.refundLimit ?? 0)) fail('FORBIDDEN', 'This amount is above your approval limit.');
      }
      if (ap.action === 'access.grant') {
        if (!JIT_PERMISSIONS.includes(requested.permission) || ![15, 30, 60].includes(requested.minutes)) fail('INVALID_ACCESS_REQUEST');
        const grant = { id: ap.id, staffId: ap.requestedById, permission: requested.permission, approvedById: c.sub,
          expiresAt: new Date(Date.now() + requested.minutes * 60_000).toISOString(), status: 'ACTIVE' as const, createdAt: new Date().toISOString() };
        const claimed = await client.models.StaffAccessGrant.create(grant);
        if (claimed.errors?.length) {
          const old = await client.models.StaffAccessGrant.get({ id: ap.id });
          if (old.data?.approvedById !== c.sub) fail('CHANGED');
        }
      }
    }
    const decided = await client.graphql({ query: `mutation DecideApproval($input: UpdateApprovalRequestInput!, $condition: ModelApprovalRequestConditionInput) { updateApprovalRequest(input: $input, condition: $condition) { id } }`, variables: {
      input: { id: ap.id, status: c.p.approve ? 'APPROVED' : 'REJECTED', decidedById: c.sub, decidedAt: new Date().toISOString() }, condition: { status: { eq: 'PENDING' } },
    } }) as any;
    if (decided.errors?.length) fail('CHANGED', 'Another reviewer already decided this request.');
    return { message: c.p.approve ? 'Approved — the requester can now run it.' : 'Rejected', target: ['ApprovalRequest', ap.id] };
  } },

  // ----- KYC / KYB -----
  'kyc.approve': { perm: 'kyc.review', sensitive: true, run: async (c) => {
    const v = await get(client.models.IdentityVerification, c.p.id);
    if (v.status !== 'MANUAL_REVIEW') fail('NOT_IN_REVIEW', 'This ID check is no longer waiting for review. Reload the queue.');
    if (!v.adultVerified && v.livenessPassed === true && v.canonicalHash) fail('AGE_NOT_CONFIRMED', 'The ID register gave no readable date of birth, so their age can’t be confirmed. Reject this check and ask them to verify with their BVN instead.');
    if (!v.adultVerified || !v.canonicalHash || !v.legalFirstName || !v.legalLastName || (v.livenessPassed !== true && (!Number.isFinite(v.livenessScore) || v.livenessScore < 0.8))) fail('REVERIFY_REQUIRED', 'The customer must repeat verification with age, identity-link and liveness evidence.');
    const claims = [v.canonicalHash];
    for (const id of [v.personHash && personClaimId(v.personHash),
      v.personVariantHash && personVariantClaimId(v.personVariantHash)].filter(Boolean) as string[]) {
      const person = await client.models.IdentityClaim.get({ id });
      if (person.errors?.length) fail('IDENTITY_CHECK_UNAVAILABLE', 'Could not check for another account. Try again.');
      if (!person.data || person.data.userId === v.userId) claims.push(id);
      else if (!c.p.approvalId) fail('IDENTITY_REVIEW_REQUIRED', 'Another account matched this ID check. Request second-admin approval.');
    }
    if (!await commitVerifiedIdentity(client, claims, { ...v, reviewedById: c.sub, reviewNote: c.reason }, true)) {
      fail('IDENTITY_REVIEW_REQUIRED', 'The identity or its review changed. Refresh the queue and check it again.');
    }
    await promoteToNin(client, v.userId, v.legalFirstName, v.legalLastName, v.idType === 'BVN' ? 'BVN' : 'NIN');
    return { message: 'NIN approved · limit raised to ₦1m', target: ['User', v.userId] };
  } },
  'kyc.reject': { perm: 'kyc.review', sensitive: true, run: async (c) => {
    const v = await get(client.models.IdentityVerification, c.p.id);
    if (v.status !== 'MANUAL_REVIEW') fail('NOT_IN_REVIEW', 'This ID check is no longer waiting for review. Reload the queue.');
    await client.models.IdentityVerification.update({ id: v.id, status: 'FAILED', failureReason: c.p.code ?? 'REJECTED_BY_REVIEW', reviewedById: c.sub, reviewNote: c.reason });
    await createActivityRecord(client, v.userId, 'AGREEMENT', 'We couldn’t verify your ID', c.p.userMessage ?? 'Try the selfie again, in good light, with your face clear. Nothing on your deals changes meanwhile.', v.userId);
    return { message: 'Rejected', target: ['User', v.userId] };
  } },
  'kyb.approve': { perm: 'kyc.review', sensitive: true, run: async (c) => {
    const b = await get(client.models.BusinessVerification, c.p.id);
    if (!KYB_WAITING.includes(b.status)) fail('NOT_IN_REVIEW', 'This business check is no longer waiting for review. Reload the queue.');
    const owner = await get(client.models.User, b.userId);
    if (!owner.ninVerifiedAt || !['NIN', 'BUSINESS'].includes(owner.kycTier)) {
      fail('IDENTITY_REQUIRED', 'Verify the customer’s ID before approving their business.');
    }
    if (!b.registeredName || String(b.registryStatus ?? '').trim().toUpperCase() !== 'ACTIVE') fail('INACTIVE', 'The CAC record must be active before approval.');
    await moneyUpdate(client, 'BusinessVerification', { id: b.id, status: 'APPROVED', reviewedById: c.sub, reviewNote: c.reason }, { status: { eq: b.status } });
    await refreshTrust(client, b.userId, { kycTier: 'BUSINESS', businessName: b.registeredName });
    const { data: [s] } = await client.models.Storefront.storefrontByOwner({ ownerId: b.userId });
    if (s) await client.models.Storefront.update({ id: s.id, isRegisteredBusiness: true });
    await createActivityRecord(client, b.userId, 'AGREEMENT', 'Business verified', 'Your “Registered business” badge is live. Account limit: ₦20,000,000.', b.userId);
    return { message: 'Business approved · limit raised to ₦20m', target: ['User', b.userId] };
  } },
  'kyb.reject': { perm: 'kyc.review', sensitive: true, run: async (c) => {
    const b = await get(client.models.BusinessVerification, c.p.id);
    if (!KYB_WAITING.includes(b.status)) fail('NOT_IN_REVIEW', 'This business check is no longer waiting for review. Reload the queue.');
    await client.models.BusinessVerification.update({ id: b.id, status: 'REJECTED', reviewedById: c.sub, reviewNote: c.reason });
    await createActivityRecord(client, b.userId, 'AGREEMENT', 'Business verification not approved', c.p.userMessage ?? 'Your documents were unclear. Please upload your CAC certificate again.', b.userId);
    return { message: 'Rejected', target: ['User', b.userId] };
  } },

  // ----- accounts -----
  'user.freeze': { perm: 'account.actions', sensitive: true, run: async (c) => {
    const u = await get(client.models.User, await customerOnly(c.p.userId));
    const username = await uname(u.id);
    await client.models.User.update({ id: u.id, accountStatus: 'FROZEN' });
    await cognito.send(new AdminDisableUserCommand({ UserPoolId: POOL(), Username: username }));
    await cognito.send(new AdminUserGlobalSignOutCommand({ UserPoolId: POOL(), Username: username }));
    return { message: 'Frozen and signed out everywhere', target: ['User', u.id], before: { accountStatus: u.accountStatus }, after: { accountStatus: 'FROZEN' } };
  } },
  'user.unfreeze': { perm: 'account.actions', sensitive: true, run: async (c) => {
    await customerOnly(c.p.userId);
    await cognito.send(new AdminEnableUserCommand({ UserPoolId: POOL(), Username: await uname(c.p.userId) }));
    const { data: u } = await client.models.User.get({ id: c.p.userId });
    const wasSuspended = u?.accountStatus === 'SUSPENDED';
    await client.models.User.update({ id: c.p.userId, accountStatus: 'ACTIVE', suspendedUntil: null, suspendCategory: null, suspendReason: null });
    return { message: wasSuspended ? 'Suspension ended. The customer can sign in again.' : 'Unfrozen', target: ['User', c.p.userId], before: { accountStatus: u?.accountStatus ?? null }, after: { accountStatus: 'ACTIVE' } };
  } },
  // Prototype "Suspend account": 30 days unless renewed, with a fixed reason list and written details.
  'user.suspend': { perm: 'account.actions', sensitive: true, run: async (c) => {
    const category = String(c.p.category ?? '');
    const why = String(c.p.why ?? '').trim();
    if (!SUSPEND_CATEGORIES.includes(category)) fail('INVALID', 'Choose a reason for the suspension.');
    if (why.length < 10) fail('INVALID', 'Give details (at least 10 characters).');
    // Re-authentication: password and authenticator code, checked again right before the suspension (prototype step 3).
    await requireReleaseAuthentication(c.sub, c.p.password, c.p.totp, cognito, true);
    const u = await get(client.models.User, await customerOnly(c.p.userId));
    const username = await uname(u.id);
    const until = new Date(Date.now() + SUSPEND_DAYS * 86400000).toISOString();
    await client.models.User.update({ id: u.id, accountStatus: 'SUSPENDED', suspendedUntil: until, suspendCategory: category, suspendReason: why });
    await cognito.send(new AdminDisableUserCommand({ UserPoolId: POOL(), Username: username }));
    await cognito.send(new AdminUserGlobalSignOutCommand({ UserPoolId: POOL(), Username: username }));
    return { message: 'Suspended for 30 days', target: ['User', u.id], before: { accountStatus: u.accountStatus }, after: { accountStatus: 'SUSPENDED', suspendedUntil: until } };
  } },
  'store.suspend': { perm: 'account.actions', sensitive: true, run: async (c) => {
    const { data: [st] } = await client.models.Storefront.storefrontByOwner({ ownerId: c.p.userId });
    if (!st) fail('NOT_FOUND');
    await client.models.Storefront.update({ id: st.id, status: 'SUSPENDED' });
    return { message: 'Storefront suspended. Buyers can no longer open it or order.', target: ['Storefront', st.id], before: { status: st.status }, after: { status: 'SUSPENDED' } };
  } },
  'store.restore': { perm: 'account.actions', sensitive: true, run: async (c) => {
    const { data: [st] } = await client.models.Storefront.storefrontByOwner({ ownerId: c.p.userId });
    if (!st) fail('NOT_FOUND');
    if (st.status !== 'SUSPENDED') fail('NOT_SUSPENDED');
    // Back to paused, so the seller decides when to go live again and the eligibility check runs then.
    await client.models.Storefront.update({ id: st.id, status: 'PAUSED' });
    return { message: 'Storefront restored as paused. The seller can go live again.', target: ['Storefront', st.id], before: { status: 'SUSPENDED' }, after: { status: 'PAUSED' } };
  } },
  /** Corrects a customer's name. Before ID verification it is the name they typed; after it, the name on their ID (four-eyes). */
  'user.changeName': { perm: 'account.access', sensitive: true, run: async (c) => {
    const u = await get(client.models.User, await customerOnly(c.p.userId));
    if (u.accountStatus === 'CLOSED') fail('ACCOUNT_CLOSED', 'This account is closed.');
    const next = cleanCustomerName(c.p.firstName, c.p.lastName);
    if (!next) fail('INVALID', 'Enter a first and last name using letters only (2 to 40 characters each).');
    const verified = nameIsVerified(u);
    if (verified && !c.p.approvalId) fail('NOT_APPROVED', 'This name came from an ID check. A second admin must approve the change.');
    const before = { firstName: u.firstName, lastName: u.lastName, ...(verified ? { legalFirstName: u.legalFirstName, legalLastName: u.legalLastName } : {}) };
    const after = { ...next!, ...(verified ? { legalFirstName: next!.firstName, legalLastName: next!.lastName } : {}) };
    if (JSON.stringify(before) === JSON.stringify(after)) fail('NO_CHANGE', 'That is already the name on the account.');
    const saved = await client.models.User.update({ id: u.id, ...after });
    if (saved.errors?.length || !saved.data) fail('SAVE_FAILED', 'The name could not be saved. Try again.');
    return { message: `Name changed to ${next!.firstName} ${next!.lastName}.`, target: ['User', u.id], before, after };
  } },
  'user.signOutAll': { perm: 'account.access', sensitive: true, run: async (c) => {
    const id = await customerOnly(c.p.userId);
    await cognito.send(new AdminUserGlobalSignOutCommand({ UserPoolId: POOL(), Username: await uname(id) }));
    return { message: 'All sessions ended. They must sign in again on every device.', target: ['User', id] };
  } },
  /** Cognito sends a reset code to the customer's own verified phone or email; staff never see or set the password. */
  'access.resetPassword': { perm: 'account.access', sensitive: true, run: async (c) => {
    const id = await customerOnly(c.p.userId);
    const { data: u } = await client.models.User.get({ id });
    if (RESTRICTED.includes(u?.accountStatus ?? '')) fail('ACCOUNT_RESTRICTED', 'The account is restricted. Lift the restriction before resetting the password.');
    try {
      await cognito.send(new AdminResetUserPasswordCommand({ UserPoolId: POOL(), Username: await uname(id) }));
    } catch (e: any) {
      if (['InvalidParameterException', 'NotAuthorizedException'].includes(e?.name)) fail('NO_VERIFIED_CONTACT', 'A reset code cannot be sent: they have no verified phone or email, or never finished sign-up.');
      if (e?.name === 'LimitExceededException') fail('TOO_MANY_RESETS', 'Too many reset codes were sent. Ask them to wait an hour.');
      throw e;
    }
    return { message: 'Reset code sent to their verified phone or email. Ask them to tap "Forgot password" and enter it.', target: ['User', id] };
  } },
  /** For a customer who lost the phone or app used for two-step sign-in. Four-eyes (DUAL_APPROVAL) and signs them out. */
  'access.clearMfa': { perm: 'account.actions', sensitive: true, run: async (c) => {
    const id = await customerOnly(c.p.userId);
    const username = await uname(id);
    const before = (await cognito.send(new AdminGetUserCommand({ UserPoolId: POOL(), Username: username }))).UserMFASettingList ?? [];
    if (!before.length) fail('NO_MFA', 'Two-step sign-in is already off for this customer.');
    await cognito.send(new AdminSetUserMFAPreferenceCommand({ UserPoolId: POOL(), Username: username,
      SMSMfaSettings: { Enabled: false, PreferredMfa: false }, SoftwareTokenMfaSettings: { Enabled: false, PreferredMfa: false } }));
    await cognito.send(new AdminUserGlobalSignOutCommand({ UserPoolId: POOL(), Username: username }));
    await createActivityRecord(client, id, 'AGREEMENT', 'Two-step sign-in turned off', 'Our support team turned off two-step sign-in at your request. Turn it on again in Profile › Security.', id);
    return { message: 'Two-step sign-in cleared and all sessions ended.', target: ['User', id], before: { mfa: before }, after: { mfa: [] } };
  } },

  // ----- disputes -----
  'dispute.assign': { perm: 'support.reply', run: async (c) => {
    const { data: s } = await client.models.StaffMember.get({ id: c.p.assigneeId ?? c.sub });
    await client.models.Dispute.update({ id: c.p.disputeId, assigneeId: s!.id, assigneeName: s!.name, stage: 'IN_REVIEW', status: 'UNDER_REVIEW', lastUpdatedBy: c.sub });
    return { message: `Assigned to ${s!.name}`, target: ['Dispute', c.p.disputeId] };
  } },
  'dispute.requestInfo': { perm: 'support.reply', run: async (c) => {
    const d = await get(client.models.Dispute, c.p.disputeId);
    if (['RESOLVED', 'DISMISSED'].includes(d.status)) fail('DISPUTE_CLOSED', 'This dispute is closed.');
    const body = typeof c.p.body === 'string' ? c.p.body.trim() : '';
    if (!body || body.length > 1000) fail('INVALID_REQUEST', 'Enter a message of up to 1,000 characters.');
    const parties: string[] = d.participants ?? [];
    const recipients = c.p.to === 'BOTH' ? parties : parties.filter(uid => uid === c.p.to);
    if (!recipients.length) fail('INVALID_REQUEST', 'Choose a party to this dispute.');
    const message = await client.models.DisputeMessage.create({
      disputeId: d.id, senderId: c.sub, senderRole: 'ADMIN', senderName: 'Cleer resolution team',
      body, participants: recipients, createdAt: new Date().toISOString(),
    });
    if (!message.data || message.errors?.length) fail('REQUEST_NOT_SENT', 'Cleer could not save the request. Try again.');
    await client.models.Dispute.update({ id: d.id, stage: 'AWAITING_INFO', lastUpdatedBy: c.sub });
    for (const uid of recipients) await createActivityRecord(client, uid, 'DISPUTE', 'Cleer needs more information', body, d.agreementId);
    return { message: 'Request sent', target: ['Dispute', d.id] };
  } },
  'dispute.decide': { perm: 'dispute.decide', sensitive: true, run: async (c) => {
    const d = await get(client.models.Dispute, c.p.disputeId);
    if (d.status === 'RESOLVED' || d.status === 'DISMISSED') fail('ALREADY_DECIDED', 'This dispute is already closed.');
    const bookingClaim = d.reason === bookingNoShowReason;
    const { decision } = c.p;
    let splitPercentToSeller = decision === 'SPLIT' ? Math.min(90, Math.max(10, Math.round(Number(c.p.splitPercentToSeller ?? 50)))) : undefined;
    if (!['RELEASE_TO_SELLER', 'REFUND_BUYER', 'SPLIT'].includes(decision)) fail('INVALID_DECISION');
    const now = new Date().toISOString();
    const status = decision === 'REFUND_BUYER' ? 'CANCELLED' : 'PROCESSING_RELEASE';
    const current = await get(client.models.Agreement, d.agreementId);
    // Only the dispute the deal is held for can be decided. A withdrawn or older one would pay out or refund a deal
    // that has moved on (the same check the parties' own dispute actions make).
    if (current.status !== 'DISPUTED' || (current.activeDisputeId && current.activeDisputeId !== d.id)) {
      fail('NOT_OPEN', 'This dispute is no longer open on the deal. Refresh and check the deal.');
    }
    if (bookingClaim) splitPercentToSeller = bookingNoShowAward(current, d.raisedById, decision);
    if (decision !== 'RELEASE_TO_SELLER' && current.collaboratorPayoutPlan && current.settlementRevision) {
      const payouts = await listAll<any>(nextToken => client.models.Payout.payoutsByAgreement({ agreementId: current.id }, { nextToken }));
      if (payouts.some(p => p.payeeId && ['PENDING', 'SUCCESSFUL'].includes(p.status))) {
        fail('PAYOUT_REVIEW_REQUIRED', 'A split payout has started. Ask finance to reconcile the transfers before deciding the refund.');
      }
    }
    // Both sides agreed to this cancellation and Cleer was only checking it: refund on the agreed terms, and nobody lost a dispute.
    const agreedCancel = decision === 'REFUND_BUYER' && !c.p.prohibited && await isAgreedCancelInReview(client, current, d);
    if (!(await moveAfterDispute(client, current, status, { statusReason: decision === 'SPLIT' ? `SPLIT:${splitPercentToSeller}` : `DISPUTE:${decision}`, ...(decision === 'REFUND_BUYER' ? { cancelReason: c.p.prohibited ? 'PROHIBITED' : agreedCancel ? agreedCancelReason(current) : 'DISPUTE_BUYER', cancelledAt: now } : {}), ...restoredDisputeHold(current, d), activeDisputeId: null, pendingDispute: null, releaseEligibleAt: now }, c.sub))) fail('CHANGED', 'This agreement changed. Refresh and check it again.');
    await client.models.Dispute.update({ id: d.id, status: 'RESOLVED', stage: 'DECIDED', decision, splitPercentToSeller, decisionNote: c.reason, decidedById: c.sub, decidedAt: now, lastUpdatedBy: c.sub });
    // RELEASE → process-payouts; REFUND → process-refund (CANCELLED). SPLIT: see HANDOFF (partial refund + partial payout).
    if (decision !== 'REFUND_BUYER') {
      const { data: a } = await client.models.Agreement.get({ id: d.agreementId });
      // Seller won → recompute trust in log-agreement-status; buyer lost a dispute they raised:
      if (a?.senderId && d.raisedById === a.senderId) await recordLostDispute(client, a.senderId, d.id);
    } else {
      const { data: a } = await client.models.Agreement.get({ id: d.agreementId });
      if (a?.recipientId && !agreedCancel) await recordLostDispute(client, a.recipientId, d.id);
    }
    await closeAgreedCancelReview(client, d, `Dispute decided: ${decision}. ${c.reason ?? ''}`.trim());
    await client.models.DisputeMessage.create({ disputeId: d.id, senderId: c.sub, senderRole: 'ADMIN', senderName: 'Cleer resolution team', body: c.p.publicNote ?? `Decision: ${decision.replace(/_/g, ' ').toLowerCase()}.`, participants: d.participants, createdAt: now });
    for (const uid of d.participants ?? []) await createActivityRecord(client, uid, 'DISPUTE', 'Dispute decided', c.p.publicNote ?? 'Open the agreement to see the decision.', d.agreementId);
    return { message: 'Decision recorded', target: ['Dispute', d.id], after: { decision, splitPercentToSeller } };
  } },

  // ----- money -----
  /** The reason is the label on the refund. The money is the same for every reason: the payment fee and courier money already spent stay out of it (no debts). */
  'refund.retryReleased': { perm: 'refund.issue', sensitive: true, run: async (c) => {
    const refund = await get(client.models.Refund, c.p.refundId);
    const agreement = await get(client.models.Agreement, refund.agreementId);
    if (agreement.status !== 'RELEASED' || refund.status !== 'FAILED' || !refund.flutterwaveRefundId ||
        !String(refund.id).startsWith(`REF-${agreement.id}-SPLIT`)) {
      fail('NOT_RETRYABLE', 'Only a failed partial refund with a verifiable provider refund can be retried here.');
    }
    await moneyUpdate(client, 'Refund', { id: refund.id, lastUpdatedBy: `REFUND_RETRY_APPROVED:${c.sub}` },
      { status: { eq: 'FAILED' } });
    return { message: 'Refund retry queued. Cleer will check that the original refund failed before sending it again.', target: ['Agreement', agreement.id] };
  } },
  'refund.issue': { perm: 'refund.issue', sensitive: true, run: async (c) => {
    const a = await get(client.models.Agreement, c.p.agreementId);
    if (!['AWAITING_RECIPIENT', 'FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'DISPUTED', 'CANCELLED', 'REJECTED'].includes(a.status!)) fail('NOT_REFUNDABLE', `Agreement is ${a.status}`);
    const reason = ['PROHIBITED', 'SELLER_NO_DELIVERY', 'PARCEL_LOST'].includes(c.p.reason) ? c.p.reason : 'ADMIN';
    const requestedAt = new Date().toISOString();
    const moved = await updateAgreementIfStatus(client, { id: a.id, status: a.status === 'REJECTED' ? 'REJECTED' : 'CANCELLED', statusReason: `CANCEL:${reason}`, cancelReason: reason, cancelledAt: a.cancelledAt ?? requestedAt, refundRequestedAt: requestedAt,
      adminFeeToBuyer: null, adminRecoverFee: null, autoReleaseBlocked: false, lastUpdatedBy: c.sub }, a.status!);
    if (!moved) fail('CHANGED', 'This agreement changed. Refresh before requesting a refund.');
    return { message: 'Refund started', target: ['Agreement', a.id], after: { reason } };
  } },
  /** v7 · review queue for agreed cancellations above ₦50,000. */
  'cancel.approve': { perm: 'refund.issue', sensitive: true, run: async (c) => {
    const a = await get(client.models.Agreement, c.p.agreementId);
    if (a.cancelRequestStatus !== 'REVIEW') fail('NOT_IN_REVIEW');
    // Only a deal still holding the money can be cancelled here. One already paying out, paid, or in a dispute is
    // decided where it is now, so the seller can't be paid and the buyer refunded for the same deal.
    if (!['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(a.status!)) fail('CHANGED', `This deal is now ${a.status}. Decide it from its current state.`);
    await client.models.Agreement.update({ id: a.id, cancelRequestStatus: 'APPROVED', lastUpdatedBy: c.sub } as any);
    await finalizeCancel(client, { ...a, cancelRequestStatus: 'APPROVED' }, agreedCancelReason(a), c.sub);
    await closeCancelException(a.id, `Approved: ${c.reason}`);
    return { message: 'Cancellation approved, refund started', target: ['Agreement', a.id] };
  } },
  'cancel.reject': { perm: 'refund.issue', sensitive: true, run: async (c) => {
    const a = await get(client.models.Agreement, c.p.agreementId);
    if (a.cancelRequestStatus !== 'REVIEW') fail('NOT_IN_REVIEW');
    // Lift only the hold this review placed; a risk/admin hold stays.
    const lift = a.autoReleaseBlockReason === 'CANCEL_REVIEW' ? { autoReleaseBlocked: false, autoReleaseBlockReason: null } : {};
    await client.models.Agreement.update({ id: a.id, cancelRequestStatus: 'REVIEW_REJECTED', ...lift, lastUpdatedBy: c.sub } as any);
    for (const u of [a.senderId, a.recipientId]) if (u) await createActivityRecord(client, u, 'AGREEMENT', 'Cancellation not approved', `Cleer couldn’t approve this cancellation: ${c.reason}. The agreement continues. Open a dispute if there’s a problem.`, a.id);
    await closeCancelException(a.id, `Rejected: ${c.reason}`);
    return { message: 'Cancellation rejected; agreement continues', target: ['Agreement', a.id] };
  } },
  /**
   * NDPA export: every record held about the user, as a file with a link for staff to send. The link is signed with
   * this function's short-lived credentials, so it can stop working within hours whatever expiry is asked for. While
   * the customer's case is still open, staff can prepare the export again to get a fresh link.
   */
  'dataExport.fulfil': { perm: 'data.export', sensitive: true, run: async (c) => {
    // Staff start from the customer's case, which names the customer and not the request.
    const forUser = typeof c.p.id === 'string' && c.p.id ? null : await customerOnly(c.p.userId);
    const mine = forUser === null ? [] : (await listAll<any>(nextToken => client.models.DataExportRequest.dataExportsByUser({ userId: forUser }, { nextToken })))
      .sort((x, y) => String(y.requestedAt).localeCompare(String(x.requestedAt)));
    const r = forUser === null ? await get(client.models.DataExportRequest, c.p.id)
      : mine.find(x => x.status === 'REQUESTED' || x.status === 'PROCESSING') ?? mine.find(x => x.status === 'SENT');
    if (!r) fail('NO_EXPORT_REQUEST', 'This customer has no data request waiting.');
    // A request that was already prepared can be prepared again (lost or dead link) only while its case is open.
    const again = r.status === 'SENT';
    if (again && !(await openExportCases(r.userId)).length) fail('ALREADY_SENT', 'This data request has already been prepared and its case is closed. The customer needs to ask again in the app.');
    if (!again && r.status !== 'REQUESTED' && r.status !== 'PROCESSING') fail('NO_EXPORT_REQUEST', 'This customer has no data request waiting.');
    // Every read by index on the customer: a scan of each table would grow with Cleer, not with the customer.
    const userId = r.userId;
    const dealsAs = (query: 'agreementsByBuyerAndDate' | 'agreementsBySellerAndDate' | 'agreementsByInitiatorAndDate', key: 'senderId' | 'recipientId' | 'initiatorId') =>
      listAll<any>((nextToken) => (client.models.Agreement as any)[query]({ [key]: userId }, { nextToken }));
    const [user, bought, sold, started, transactions, raised, activities, destinations, verifications] = await Promise.all([
      client.models.User.get({ id: userId }),
      dealsAs('agreementsByBuyerAndDate', 'senderId'),
      dealsAs('agreementsBySellerAndDate', 'recipientId'),
      dealsAs('agreementsByInitiatorAndDate', 'initiatorId'),
      listAll<any>((nextToken) => client.models.Transaction.transactionsByOwnerAndDate({ owner: userId }, { nextToken })),
      listAll<any>((nextToken) => client.models.Dispute.disputesByRaiser({ raisedById: userId }, { nextToken })),
      listAll<any>((nextToken) => client.models.Activity.listActivitiesByUser({ userId }, { nextToken })),
      listAll<any>((nextToken) => client.models.PayoutDestination.payoutDestinationsByUser({ userId }, { nextToken })),
      listAll<any>((nextToken) => client.models.IdentityVerification.identityVerificationsByUser({ userId }, { nextToken })),
    ]);
    const agreements = [...new Map([...bought, ...sold, ...started].map(a => [a.id, a])).values()];
    // Disputes and chats on every deal the customer is part of, not only the disputes they opened.
    const disputeById = new Map<string, any>(raised.map(d => [d.id, d]));
    const chats: any[] = [];
    for (const a of agreements) {
      for (const d of await listAll<any>(nextToken => client.models.Dispute.disputesByAgreementId({ agreementId: a.id }, { nextToken }))) disputeById.set(d.id, d);
      chats.push(...await listAll<any>(nextToken => client.models.AgreementMessage.messagesByAgreement({ agreementId: a.id }, { nextToken })));
    }
    const disputes = [...disputeById.values()];
    const key = `exports/${r.userId}/${r.id}.json`;
    const s3 = new S3Client({});
    await s3.send(new PutObjectCommand({ Bucket: process.env.VAULT_BUCKET!, Key: key, ContentType: 'application/json',
      Body: JSON.stringify({ exportedAt: new Date().toISOString(), user: user.data, agreements, transactions, disputes, chats, activities, payoutAccounts: destinations, identityChecks: verifications.map(({ ninHash, selfieKey, ...v }) => v) }, null, 2) }));
    await client.models.DataExportRequest.update({ id: r.id, status: 'SENT', fileKey: key, sentAt: new Date().toISOString() });
    return { message: 'Export ready. Send the link to the customer now, within 72 hours of their request. The link can stop working within hours.', target: ['DataExportRequest', r.id],
      data: { email: r.email ?? null, url: await getSignedUrl(s3, new GetObjectCommand({ Bucket: process.env.VAULT_BUCKET!, Key: key }), { expiresIn: 604_800 }) } };
  } },
  /** Closes a customer's data-request case once the link has been sent. For the staff who prepare exports, who may not hold risk.manage. */
  'dataExport.close': { perm: 'data.export', run: async (c) => {
    const e = await get(client.models.ExceptionCase, c.p.id);
    if (e.kind !== 'DATA_EXPORT') fail('NOT_DATA_EXPORT', 'This is not a data request case.');
    if (e.status === 'RESOLVED') fail('ALREADY_RESOLVED', 'This case is already resolved.');
    const resolution = String(c.p.resolution ?? '').trim();
    if (!resolution) fail('RESOLUTION_REQUIRED', 'Say what you did, for example when the link was emailed.');
    const sent = e.userId ? (await listAll<any>(nextToken => client.models.DataExportRequest.dataExportsByUser({ userId: e.userId }, { nextToken }))).some(x => x.status === 'SENT') : false;
    if (!sent) fail('EXPORT_NOT_PREPARED', 'Prepare the export and send the link before you close this case.');
    await client.models.ExceptionCase.update({ id: e.id, status: 'RESOLVED', assigneeId: e.assigneeId ?? c.sub, resolution });
    return { message: 'Case resolved', target: ['ExceptionCase', e.id] };
  } },
  // A courier's extra bill goes to whoever caused it. Never to Cleer.
  'delivery.charge': { perm: 'delivery.manage', sensitive: true, run: async (c) => {
    const a = await get(client.models.Agreement, c.p.agreementId);
    const { data: shipment } = await client.models.Shipment.get({ id: c.p.shipmentId ?? a.activeShipmentId ?? '' });
    const r = await recordDeliveryCharge(client, { agreement: a, shipment, kind: c.p.kind, amount: Number(c.p.amount), payer: c.p.payer, ref: String(c.p.ref ?? '') });
    const label = CHARGE_LABELS[c.p.kind as ChargeKind], amount = `₦${Number(c.p.amount).toLocaleString('en-NG')}`;
    if (r.userId) await createActivityRecord(client, r.userId, 'DELIVERY', label, r.payer === 'SELLER'
      ? `The courier billed ${amount}. It will be taken from your payout for this deal.`
      : `The courier billed ${amount}. It will be taken from any money returned to you on this deal.`, a.id);
    return { message: `${label} of ${amount} put on the ${r.payer.toLowerCase()}.`, target: ['Agreement', a.id], after: { kind: c.p.kind, amount: Number(c.p.amount), payer: r.payer, ref: c.p.ref } };
  } },
  'nonDeliveryDay.add': { perm: 'delivery.manage', sensitive: true, run: async (c) => {
    const date = String(c.p.date ?? ''), state = String(c.p.state ?? '*').trim() || '*';
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || Number.isNaN(Date.parse(date))) fail('INVALID_DATE', 'Enter the date as YYYY-MM-DD.');
    if (date < new Date(Date.now() - 14 * 86_400_000).toISOString().slice(0, 10)) fail('INVALID_DATE', 'That day is more than two weeks ago.');
    const id = `${date}#${state.toLowerCase()}`;
    const made = await client.models.NonDeliveryDay.create({ id, date, state, reason: String(c.p.note ?? c.reason ?? '').slice(0, 200), createdById: c.sub, createdAt: new Date().toISOString() } as any);
    if (made.errors?.length) fail('ALREADY_LISTED', 'That day is already listed.');
    return { message: `${date} is a non-delivery day ${state === '*' ? 'everywhere' : `in ${state}`}. Delivery deadlines pause on it.`, target: ['NonDeliveryDay', id], after: { date, state } };
  } },
  // A notice for every customer while banks, payouts, codes or couriers are slow. It always ends by itself.
  'notice.post': { perm: 'team.manage', sensitive: true, run: async (c) => {
    const cleaned = cleanNotice(c.p);
    if (cleaned.ok === false) return fail(cleaned.code, cleaned.message);
    const live = (await listAll<any>(nextToken => client.models.ServiceNotice.list({ limit: 200, nextToken }))).filter(n => noticeIsLive(n));
    if (live.length >= RULES.serviceNotices.shownAtOnce) fail('TOO_MANY_NOTICES', `There are already ${live.length} notices showing. End one first, so customers are not shown a wall of notices.`);
    const id = randomUUID();
    const made = await client.models.ServiceNotice.create({ id, ...cleaned.notice, createdById: c.sub, createdAt: cleaned.notice.startsAt } as any);
    if (made.errors?.length) fail('NOTICE_FAILED', 'The notice could not be saved. Try again.');
    return { message: `The notice is showing to every customer until ${new Date(cleaned.notice.endsAt).toLocaleString('en-NG', { timeZone: 'Africa/Lagos', day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' })}.`, target: ['ServiceNotice', id], after: { kind: cleaned.notice.kind, title: cleaned.notice.title, body: cleaned.notice.body, endsAt: cleaned.notice.endsAt } };
  } },
  'notice.end': { perm: 'team.manage', sensitive: true, run: async (c) => {
    const row = await get(client.models.ServiceNotice, c.p.id);
    if (!noticeIsLive(row)) fail('NOTICE_NOT_LIVE', 'That notice is no longer showing.');
    await client.models.ServiceNotice.update({ id: row.id, endedAt: new Date().toISOString(), endedById: c.sub } as any);
    return { message: 'The notice has been taken down.', target: ['ServiceNotice', row.id], before: { title: row.title, endsAt: row.endsAt } };
  } },
  'nonDeliveryDay.remove': { perm: 'delivery.manage', sensitive: true, run: async (c) => {
    const row = await get(client.models.NonDeliveryDay, c.p.id);
    await client.models.NonDeliveryDay.delete({ id: row.id });
    return { message: `${row.date} removed.`, target: ['NonDeliveryDay', row.id], before: { date: row.date, state: row.state } };
  } },
  // Retired name, kept so an older console gets a plain answer.
  'fee.waive': { perm: 'refund.issue', sensitive: true, run: async () => fail('NOT_ALLOWED', 'Use “Write off” on the old seller debts list instead.') },
  /**
   * Closes a debt left on a seller by the old rules (before 8 Dec 2026 a seller-caused cancel billed the seller's next
   * payout). Nothing is taken from payouts any more, so an open row only clutters the books: this marks it WAIVED.
   * Cleer carries the amount, so it takes a reason, a second admin, and an audit record. Only an OPEN row can be
   * written off; one already taken from a payout is history and stays.
   */
  'debt.writeOff': { perm: 'refund.issue', sensitive: true, run: async (c) => {
    const row = await get(client.models.FeeRecovery, c.p.id);
    if (row.status !== 'OPEN') fail('NOT_OPEN', 'This debt is no longer open.');
    // A courier charge still to come out of its own deal's payout is not an old debt: it is taken there.
    if (String(row.id).startsWith('DCH-')) {
      const deal = row.agreementId ? (await client.models.Agreement.get({ id: row.agreementId })).data : null;
      if (deal && !['RELEASED', 'CANCELLED', 'REJECTED'].includes(deal.status ?? '')) fail('NOT_OLD_DEBT', 'This courier charge will come out of this deal’s own payout. It can’t be written off while the deal is open.');
    }
    const r = await client.graphql({ query: `mutation WriteOffDebt($input: UpdateFeeRecoveryInput!, $condition: ModelFeeRecoveryConditionInput) { updateFeeRecovery(input: $input, condition: $condition) { id } }`,
      variables: { input: { id: row.id, status: 'WAIVED', waivedById: c.sub }, condition: { status: { eq: 'OPEN' } } } }) as any;
    if (r.errors?.length || !r.data?.updateFeeRecovery) fail('CHANGED', 'This debt just changed. Refresh and try again.');
    return { message: 'Debt written off.', target: ['FeeRecovery', row.id],
      before: { status: 'OPEN', amount: row.amount, sellerId: row.sellerId, agreementId: row.agreementId, reason: row.reason }, after: { status: 'WAIVED' } };
  } },
  /** Clears the payout hold set by process-payouts after 3 failures or a name mismatch; gives 3 more attempts. */
  /**
   * A courier lost the parcel and its insurance paid Cleer: send the seller the item's value. One person records the
   * amount and the courier's settlement reference; a second approves (DUAL_APPROVAL). Capped at the item's value, once
   * per deal, filed under its own ledger. The next payout sweep sends it (shared/insurance-payout.ts).
   */
  'delivery.insurancePayout': { perm: 'refund.issue', sensitive: true, run: async (c) => {
    const a = await get(client.models.Agreement, c.p.agreementId);
    const problem = insuranceClaimProblem(a, c.p.amount, c.p.courierReference);
    if (problem) fail('INVALID_CLAIM', problem);
    try {
      await queueInsurancePayout(client, a, Number(c.p.amount), String(c.p.courierReference), c.sub);
    } catch (e: any) {
      const [code, msg] = String(e?.message ?? '').split('|');
      fail(code || 'SAVE_FAILED', msg || 'The payout could not be saved. Try again.');
    }
    return { message: 'Insurance payout approved — the next 5-minute sweep sends it to the seller', target: ['Agreement', a.id] };
  } },
  'payout.retry': { perm: 'payout.retry', sensitive: true, run: async (c) => {
    const a = await get(client.models.Agreement, c.p.agreementId);
    if (!(await payoutWaiting(client, a))) fail('NOT_PROCESSING', 'This agreement is not waiting for a payout.');
    const failed = await failedPayoutCount(client, a.id);
    await client.models.Agreement.update({ id: a.id, payoutHold: false, payoutHoldReason: null, payoutAttemptsBase: failed, lastUpdatedBy: c.sub });
    return { message: 'Payout queued — the next 5-minute sweep will retry', target: ['Agreement', a.id] };
  } },
  /**
   * A payout is waiting only because the seller's bank account is new (shared/new-bank-hold.ts). Staff who have
   * checked with the seller end that one account's wait early. Four-eyes (DUAL_APPROVAL). Never lifts an account
   * lock, a name mismatch or any other hold.
   */
  'payout.releaseNewBankHold': { perm: 'payout.retry', sensitive: true, run: async (c) => {
    const a = await get(client.models.Agreement, c.p.agreementId);
    if (a.payoutHold || !(await payoutWaiting(client, a))) fail('NOT_WAITING', 'This deal is not waiting on a new bank account.');
    const { data: d } = await client.models.PayoutDestination.get({ accountNumber: a.recipientAccountNumber, bankCode: a.recipientBankCode });
    if (!d || d.userId !== a.recipientId) fail('INVALID_DESTINATION', 'The account must belong to the seller.');
    const seller = await get(client.models.User, a.recipientId);
    const wait = newBankWaitFor(seller as any, d, Date.now(), await holdReleased(seller.id, d!), await onlyBank(client, seller.id, d));
    if (wait && 'locked' in wait) fail('ACCOUNT_LOCKED', 'This seller’s payouts are paused for another reason (an account lock). That cannot be released here.');
    if (!wait) fail('NOT_WAITING', 'This bank account is not waiting any more. The payout goes out on the next 5-minute sweep.');
    const now = new Date().toISOString();
    if (!(await recordHoldRelease(seller.id, d!, c.sub))) fail('SAVE_FAILED', 'The release could not be saved. Try again.');
    if ((Date.parse((seller as any).firstPayoutHoldUntil ?? '') || 0) > Date.now()) {
      const lifted = await client.models.User.update({ id: seller.id, firstPayoutHoldUntil: now } as any);
      if (lifted.errors?.length) fail('SAVE_FAILED', 'The release could not be saved. Try again.');
    }
    return { message: 'New-bank wait ended. The payout goes out on the next 5-minute sweep.', target: ['Agreement', a.id], before: { waitUntil: (wait as any).until }, after: { account: `••${d!.accountNumber.slice(-4)}` } };
  } },
  /**
   * The bank's name for the seller's payout account failed the automatic check, but staff can see it is the same
   * person (a spelling the matcher does not know). Accepts that exact bank name for that one account and frees the
   * payout. Four-eyes (DUAL_APPROVAL). The seller's verified name is not changed.
   */
  'payout.acceptName': { perm: 'payout.retry', sensitive: true, run: async (c) => {
    const a = await get(client.models.Agreement, c.p.agreementId);
    if (a.payoutHoldReason !== 'NAME_MISMATCH' || !(await payoutWaiting(client, a))) fail('NOT_NAME_HOLD', 'This payout is not on hold for a name mismatch.');
    const { data: d } = await client.models.PayoutDestination.get({ accountNumber: a.recipientAccountNumber, bankCode: a.recipientBankCode });
    if (!d || d.userId !== a.recipientId) fail('INVALID_DESTINATION', 'The account must belong to the seller.');
    const bankName = String((d as any).bankResolvedName ?? '').trim();
    if (!bankName) fail('NO_BANK_NAME', 'The bank’s name for this account is not on file yet. Press “Retry payout” once, then try again.');
    // The request names the bank name the staff member saw; if the bank now says something else, start again.
    if (String(c.p.bankName ?? '').trim() !== bankName) fail('BANK_NAME_CHANGED', 'The bank’s name for this account has changed. Reload and check it again.');
    const failed = await failedPayoutCount(client, a.id);
    await client.models.PayoutDestination.update({ accountNumber: d.accountNumber, bankCode: d.bankCode, nameAcceptedName: bankName, nameAcceptedBy: c.sub, nameAcceptedAt: new Date().toISOString() } as any);
    await client.models.Agreement.update({ id: a.id, payoutHold: false, payoutHoldReason: null, payoutAttemptsBase: failed, lastUpdatedBy: c.sub });
    return { message: 'Bank name accepted. The payout goes out on the next 5-minute sweep.', target: ['Agreement', a.id], after: { acceptedBankName: bankName, account: `••${d.accountNumber.slice(-4)}` } };
  } },
  /**
   * Bank-Check, new surname (shared/bank-check-outcome.ts): the person sent ₦50 from an account whose surname differs
   * from their verified one and uploaded a marriage certificate or deed poll. Accept: the account becomes their payout
   * bank (with the usual new-bank hold). Refuse: it does not, and they are told to use an account in their verified name.
   */
  'bankCheck.decideName': { perm: 'kyc.review', sensitive: true, run: async (c) => {
    const bc: any = await get(client.models.BankCheck, c.p.id);
    if (bc.status !== 'REVIEW' || bc.outcome !== 'SURNAME_CHANGED') fail('NOT_IN_REVIEW', 'This bank check is not waiting for a decision.');
    if (!bc.proofKey) fail('NO_PROOF', 'The customer has not uploaded proof yet.');
    const caseId = `BANK-NAME-${bc.id}`;
    const closeCase = (resolution: string) => client.models.ExceptionCase.update({ id: caseId, status: 'RESOLVED', resolution, assigneeId: c.sub }).catch(() => null);
    if (c.p.approve !== true) {
      await client.models.BankCheck.update({ id: bc.id, status: 'MISMATCH', outcome: 'SURNAME_REFUSED' } as any);
      await createActivityRecord(client, bc.userId, 'PAYMENT', 'Bank not added', 'We couldn’t match your proof to the name on that bank account, so it was not added as your payout bank. Start the bank check again from an account in your verified name, or contact support.');
      await closeCase(`Refused by ${c.name}`);
      return { message: 'Refused. The customer has been told.', target: ['User', bc.userId], after: { outcome: 'SURNAME_REFUSED' } };
    }
    const key = { accountNumber: String(bc.senderAccountNumber ?? ''), bankCode: String(bc.senderBankCode ?? '') };
    if (!key.accountNumber || !key.bankCode) fail('NO_ACCOUNT', 'This bank check has no account to add.');
    const existing = await client.models.PayoutDestination.get(key);
    if (existing.errors?.length) fail('TRY_AGAIN', 'The payout account could not be checked. Try again.');
    if (existing.data && existing.data.userId !== bc.userId) fail('ACCOUNT_IN_USE', 'That bank account is already linked to another Cleer account.');
    if (!existing.data) {
      const made = await client.models.PayoutDestination.create({ userId: bc.userId, accountName: bc.senderAccountName, ...key, bankName: bc.bankName, currency: 'NGN',
        // The bank's name differs from the verified one by the surname staff just accepted: later payouts use it.
        nameAcceptedName: bc.senderAccountName, nameAcceptedBy: c.sub, nameAcceptedAt: new Date().toISOString() } as any);
      if (made.errors?.length || !made.data) fail('SAVE_FAILED', 'The payout account could not be added. Try again.');
    }
    await client.models.BankCheck.update({ id: bc.id, status: 'MATCHED', outcome: 'SURNAME_ACCEPTED', payoutDestinationId: `${key.accountNumber}:${key.bankCode}` } as any);
    await holdForNewBank(client, bc.userId);
    await createActivityRecord(client, bc.userId, 'PAYMENT', 'Bank confirmed', `We checked your proof of name change. ${bc.bankName ?? 'Your bank'} ••${bc.senderAccountLast4 ?? ''} is now your payout bank.`);
    await closeCase(`Accepted by ${c.name}`);
    return { message: 'Accepted. The account is now their payout bank.', target: ['User', bc.userId], after: { account: `••${key.accountNumber.slice(-4)}` } };
  } },
  'payout.changeDestination': { perm: 'payout.retry', sensitive: true, run: async (c) => {
    const a = await get(client.models.Agreement, c.p.agreementId);
    // Staff choose from the seller's saved accounts by bank and last four digits; the full number is never shown to them.
    const d = a.recipientId ? await findSellerPayoutAccount(client, a.recipientId, c.p) : null;
    if (!d) fail('INVALID_DESTINATION', 'Choose one of the seller’s own saved payout accounts.');
    // The failures so far were on the old account, so the new one gets its own three attempts.
    const failed = await failedPayoutCount(client, a.id);
    await client.models.Agreement.update({ id: a.id, recipientAccountNumber: d.accountNumber, recipientBankCode: d.bankCode, payoutHold: false, payoutHoldReason: null, payoutAttemptsBase: failed, lastUpdatedBy: c.sub });
    return { message: 'Payout account updated. The payout goes out on the next 5-minute sweep.', target: ['Agreement', a.id], before: { acct: a.recipientAccountNumber }, after: { acct: d.accountNumber } };
  } },
  'release.unblock': { perm: 'dispute.decide', sensitive: true, run: async (c) => {
    const held = await get(client.models.Agreement, c.p.agreementId);
    // A hold placed by an open dispute or cancellation review is lifted by deciding that case, not from here.
    if (held.activeDisputeId || held.pendingDispute || held.status === 'DISPUTED' || String(held.autoReleaseBlockReason ?? '').startsWith('DISPUTE') || held.cancelRequestStatus === 'REVIEW' || held.cancelRequestStatus === 'PENDING') fail('HOLD_HAS_OPEN_CASE', 'Decide the open dispute or cancellation first.');
    if (!held.autoReleaseBlocked) fail('NOT_BLOCKED', 'This agreement is not on hold.');
    const shipment = held.activeShipmentId ? (await client.models.Shipment.get({ id: held.activeShipmentId })).data : null;
    // A courier reported that this delivery failed. Staff cannot release past that on their own word: only once the
    // buyer has confirmed they got the item (otherwise refund or decide it as a dispute).
    if (held.autoReleaseBlockReason === 'COURIER_FAILED') {
      const events = shipment ? await listAll<any>(nextToken => client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: shipment.id }, { nextToken })) : [];
      if (!events.some((e: any) => e.type === 'BUYER_CONFIRMED')) fail('COURIER_FAILED_HOLD', 'The courier reported this delivery failed. Release only after the buyer confirms they received it; otherwise refund the buyer or decide it as a dispute.');
    }
    // Recorded as staff's decision on this delivery, which the release rule honours: lifting the hold alone would let
    // the next check put the same hold straight back.
    await client.models.Agreement.update({ id: c.p.agreementId, autoReleaseBlocked: false, autoReleaseBlockReason: null, releaseEligibleAt: new Date().toISOString(),
      releaseApprovedFor: held.activeShipmentId ?? null, lastUpdatedBy: c.sub } as any);
    if (shipment) await appendDeliveryEvent(client, shipment, { type: 'ADMIN_NOTE', source: 'ADMIN', actorId: c.sub, note: `Staff approved release${c.reason ? `: ${String(c.reason).slice(0, 200)}` : ''}` });
    return { message: 'Release approved. The payment goes out on the next check.', target: ['Agreement', c.p.agreementId] };
  } },

  // ----- deliveries -----
  'delivery.note': { perm: 'delivery.manage', run: async (c) => {
    const s = await get(client.models.Shipment, c.p.shipmentId);
    await appendDeliveryEvent(client, s, { type: 'ADMIN_NOTE', source: 'ADMIN', actorId: c.sub, note: c.p.note });
    return { message: 'Note added to proof chain', target: ['Shipment', s.id] };
  } },
  /**
   * Closes a courier booking the seller could not cancel in the app, or one left unclear (under review), after staff
   * have settled it with the courier. The courier's cost stays paid unless staff confirm the courier refunded it in full
   * (courierRefunded), in which case the payments that covered it are unused again. Cleer pays nothing either way.
   */
  'delivery.close': { perm: 'delivery.manage', sensitive: true, run: async (c) => {
    const a = await get(client.models.Agreement, c.p.agreementId);
    if (!a.activeShipmentId) fail('NOT_AVAILABLE', 'This deal has no open delivery.');
    const s = (await client.models.Shipment.get({ id: a.activeShipmentId })).data;
    const kind = s ? kindOf(s) : null;
    if (s && kind !== 'COURIER_BOOKED' && kind !== 'COURIER_PRACTICE') fail('NOT_AVAILABLE', 'Only a courier booked through Cleer is closed here.');
    const refunded = c.p.courierRefunded === true;
    const failedBooking = s && ['FAILED', 'CANCELLED'].includes(s.status ?? '');
    if (s && !isActive(s) && !(refunded && failedBooking)) fail('NOT_AVAILABLE', 'This delivery is already closed.');
    if (!s && !['PENDING', 'REVIEW'].includes(a.deliveryBookingState)) fail('NOT_AVAILABLE', 'This deal has no booking to close.');
    if (s && !failedBooking) {
      await courierByName(s.provider!).cancel(s.providerRef!).catch(() => undefined); // best effort: staff have already spoken to the courier
      await moveShipment(client, s, canMove(kindOf(s), s.status!, 'CANCELLED') ? 'CANCELLED' : 'FAILED');
      await appendDeliveryEvent(client, s, { type: 'CANCELLED', source: 'ADMIN', actorId: c.sub, note: `Closed by Cleer${refunded ? ' · courier refunded the cost' : ' · courier cost stays paid'}${c.reason ? `: ${String(c.reason).slice(0, 200)}` : ''}` });
    }
    // Only what this booking used comes back (a booking with no delivery record yet used whatever its reservation marked).
    const used = s ? { held: Number(s.paidFromHeld) > 0, topUp: Number(s.paidFromTopUp) > 0, seller: Number(s.paidFromSeller) > 0 }
      : { held: a.deliveryFeeState === 'BOOKED', topUp: a.deliveryTopUpUsed === true, seller: a.deliverySellerPaymentUsed === true };
    const unpay = refunded ? {
      ...(used.held && a.deliveryFeeState === 'BOOKED' ? { deliveryFeeState: 'QUOTED', deliveryBookedPrice: null } : {}),
      ...(used.seller && a.deliverySellerPaymentUsed ? { deliverySellerPaymentUsed: false } : {}),
    } : {};
    if (!await updateAgreementIf(client, { id: a.id, activeShipmentId: null, deliveryBookingState: null, lastUpdatedBy: c.sub, ...unpay } as any, { activeShipmentId: { eq: a.activeShipmentId } })) fail('CHANGED');
    if (refunded) {
      if (used.seller && a.deliverySellerPaymentUsed) await unspendSellerPayment(client, a);
      if (used.topUp) await releaseTopUp(client, a);
    }
    const text = refunded ? 'Cleer closed the courier booking with the courier. The delivery money is held again for another way to deliver.'
      : 'Cleer closed the courier booking with the courier. The courier was already paid, so that cost stays spent. Choose another way to deliver.';
    for (const id of [a.senderId, a.recipientId]) if (id) await createActivityRecord(client, id, 'DELIVERY', 'Courier booking closed', text, a.id).catch(() => undefined);
    return { message: refunded ? 'Booking closed; payments are unused again' : 'Booking closed; the courier cost stays paid', target: ['Agreement', a.id] };
  } },
  'delivery.retryReturn': { perm: 'dispute.decide', sensitive: true, run: async (c) => {
    const d = await get(client.models.Dispute, c.p.disputeId);
    const a = await get(client.models.Agreement, d.agreementId);
    const info = returnInfo(d);
    const buyerPaid = d.returnPayer === 'BUYER';
    if (d.returnState !== 'REVIEW' || !d.awaitingReturn || a.status !== 'DISPUTED' ||
        a.activeDisputeId !== d.id || !info.shipmentId || (!buyerPaid && !info.paymentId)) {
      fail('NOT_AVAILABLE', 'This case has no failed return to rebook.');
    }
    if (typeof c.p.courierRefundReference !== 'string' || !/^[A-Za-z0-9_-]{3,80}$/.test(c.p.courierRefundReference)) {
      fail('INVALID_REFERENCE', 'Enter the confirmed courier refund reference.');
    }
    const shipment = await get(client.models.Shipment, info.shipmentId!);
    if (shipment.returnForDisputeId !== d.id || !['FAILED', 'CANCELLED'].includes(shipment.status)) {
      fail('NOT_AVAILABLE', 'Wait for the previous return to close before rebooking.');
    }
    if (buyerPaid) {
      const refs = String(a.deliveryChargeRefs ?? '').split(',').filter(Boolean);
      const ref = `DCH-${shipment.id}-RETURN-${returnChargeReference(shipment.providerRef, d.id)}`;
      if (refs.includes(ref)) {
        const charges = Math.round((Number(a.deliveryChargesBuyer ?? 0) - Number(shipment.quotedPrice ?? 0)) * 100) / 100;
        if (!(shipment.quotedPrice > 0) || charges < Number(a.deliveryChargesTaken ?? 0)) {
          fail('REFUND_REVIEW_REQUIRED', 'Review the existing courier deduction before booking again.');
        }
        await moneyUpdate(client, 'Agreement', { id: a.id, deliveryChargesBuyer: charges,
          deliveryChargeRefs: refs.filter(id => id !== ref).join(','), lastUpdatedBy: c.sub }, {
          status: { eq: 'DISPUTED' }, activeDisputeId: { eq: d.id },
          deliveryChargesBuyer: { eq: a.deliveryChargesBuyer }, deliveryChargeRefs: { eq: a.deliveryChargeRefs },
        });
      }
    } else {
      const payments = await Promise.all([...(info.priorPaymentIds ?? []), info.paymentId!].map(id => get(client.models.Agreement, id)));
      if (payments.some(payment => payment.deliveryParentAgreementId !== a.id ||
        !['FUNDED', 'IN_PROGRESS'].includes(payment.status) || payment.payoutHold)) {
        fail('NOT_AVAILABLE', 'A return payment is unavailable. Review the payments before rebooking.');
      }
      for (const payment of payments) {
        await moneyUpdate(client, 'Agreement', { id: payment.id, deliveryFeeState: 'QUOTED', deliveryBookedPrice: null, lastUpdatedBy: c.sub },
          { status: { eq: payment.status }, ...(payment.updatedAt ? { updatedAt: { eq: payment.updatedAt } } : {}) });
      }
    }
    await moneyUpdate(client, 'Dispute', { id: d.id, returnState: buyerPaid ? 'RETRY_READY' : 'WAITING_FOR_SELLER',
      returnInfo: JSON.stringify({ ...info, shipmentId: undefined, bookingAttempt: (info.bookingAttempt ?? 0) + 1 }),
      lastUpdatedBy: c.sub }, { returnState: { eq: 'REVIEW' }, awaitingReturn: { eq: true } });
    return { message: buyerPaid ? 'The buyer can now book a new return.' : 'Return queued for a new quote using the existing payment.', target: ['Dispute', d.id],
      after: { previousShipmentId: shipment.id, courierRefundReference: c.p.courierRefundReference } };
  } },
  'delivery.parkConfirm': { perm: 'delivery.manage', run: async (c) => {
    const s = await get(client.models.Shipment, c.p.shipmentId);
    // Only a bus parcel on its way can reach a park; anything else would stop tracking or move a delivery backwards.
    if (kindOf(s) !== 'BUS' || s.status !== 'IN_TRANSIT') fail('NOT_AVAILABLE', 'Only a bus parcel that is on its way can be marked as at the park.');
    await moveShipment(client, s, 'AT_PARK');
    await appendDeliveryEvent(client, s, { type: 'AT_PARK', source: 'PARK_OFFICE', actorId: c.sub, note: `Confirmed by phone with ${c.p.officeName ?? 'park office'}` });
    return { message: 'Park arrival recorded', target: ['Shipment', s.id] };
  } },

  // ----- exceptions -----
  /** Lifts an identity-verification lock (5 failures in 7 days). Earlier attempts stop counting from this moment. */
  /**
   * A fresh start for someone who used today's 3 tries (for example after the ID service misread their checks).
   * Earlier attempts stop counting, exactly as after an unlock.
   */
  'identity.allowRetry': { perm: 'kyc.review', sensitive: true, run: async (c) => {
    const id = await customerOnly(c.p.userId);
    const lock = (await client.models.IdentityLock.get({ id })).data;
    if (lock?.lockedAt && (!lock.unlockedAt || lock.unlockedAt < lock.lockedAt)) fail('IDENTITY_LOCKED', 'Verification is locked. Use Unlock instead.');
    const now = new Date().toISOString();
    const write = lock
      ? await client.models.IdentityLock.update({ id, unlockedAt: now, unlockedBy: c.sub })
      : await client.models.IdentityLock.create({ id, unlockedAt: now, unlockedBy: c.sub });
    if (write.errors?.length) fail('UPDATE_FAILED', 'Couldn’t reset their tries. Nothing has changed. Try again.');
    await createActivityRecord(client, id, 'AGREEMENT', 'You can verify your ID again', 'Our team reset your ID tries. Open Profile › Verify ID and take your selfie in good light.', id);
    return { message: 'They can try ID verification again', target: ['User', id] };
  } },
  'identity.unlock': { perm: 'kyc.review', sensitive: true, run: async (c) => {
    const lock = (await client.models.IdentityLock.get({ id: c.p.userId })).data;
    if (!lock?.lockedAt || (lock.unlockedAt && lock.unlockedAt >= lock.lockedAt)) fail('NOT_LOCKED', 'This account is not locked.');
    await client.models.IdentityLock.update({ id: lock.id, unlockedAt: new Date().toISOString(), unlockedBy: c.sub });
    return { message: 'Identity verification unlocked', target: ['User', lock.id] };
  } },
  /** Asks a customer still at phone level (an account opened before ID was required) to verify their ID. */
  'identity.askReverify': { perm: 'kyc.review', sensitive: true, run: async (c) => {
    const u = await get(client.models.User, await customerOnly(c.p.userId));
    if (['NIN', 'BUSINESS'].includes(u.kycTier)) fail('ALREADY_VERIFIED', 'This customer has already verified their ID.');
    if (u.accountStatus === 'CLOSED') fail('CLOSED', 'This account is closed.');
    await createActivityRecord(client, u.id, 'AGREEMENT', 'Verify your ID to keep using Cleer', 'Cleer now checks every account’s ID. Open Profile › Verify ID: it takes about 2 minutes with your NIN or BVN and a selfie.', u.id);
    return { message: 'Asked them to verify their ID', target: ['User', u.id] };
  } },
  /**
   * One decision on several identity cases (at most BULK_LIMIT). The caller must hold the single action's permission,
   * a second admin approves the batch whenever the single action needs one (checked before run, in the handler), and
   * every case is checked, linked-account screened and written to the audit log on its own. One case that fails does
   * not stop the rest; it is reported and logged as failed.
   */
  'identity.bulk': { perm: 'kyc.review', sensitive: true, run: async (c) => {
    const { action, field, ids } = bulkRequest(c.p);
    const inner = ACTIONS[action];
    if (!can(c.role, inner.perm, c.overrides)) {
      await writeStaffAudit(client, { actorId: c.sub, actorName: c.name, action: `denied:${action}`, reason: 'Role does not hold this permission (bulk)', sensitive: true, ip: c.ip, createdAt: new Date().toISOString() });
      fail('FORBIDDEN', `Your role (${c.role}) can’t ${action}.`);
    }
    const done: string[] = [], failed: { id: string; message: string }[] = [];
    for (const id of ids) {
      const p = { [field]: id };
      let row: any;
      try {
        if (c.policy?.blockLinkedAccounts) await enforceLinkedAccount(client, c.staff, action, p);
        const out = await inner.run({ ...c, p });
        done.push(id);
        row = { action, targetType: out.target?.[0], targetId: out.target?.[1] ?? id, before: JSON.stringify(out.before ?? null), after: JSON.stringify(out.after ?? null) };
      } catch (error: any) {
        const text = String(error?.message ?? error);
        const message = text.includes('|') ? text.slice(text.indexOf('|') + 1) : 'Could not be done.';
        failed.push({ id, message });
        row = { action: `failed:${action}`, targetType: field === 'id' ? 'IdentityVerification' : 'User', targetId: id, after: JSON.stringify({ error: message }) };
      }
      // The batch's own attempt row was written before it started; a case whose row fails raises the alarm.
      await writeStaffAudit(client, { actorId: c.sub, actorName: c.name, ...row, reason: c.reason, sensitive: !!inner.sensitive, ip: c.ip, createdAt: new Date().toISOString() });
    }
    return { message: failed.length ? `${done.length} done, ${failed.length} not done (first: ${failed[0].message})` : `${done.length} done.`, data: { done, failed },
      target: ['IdentityBulk', action], after: { action, done, failed: failed.map(f => f.id) } };
  } },
  /**
   * Removes a verified identity: frees the NIN/BVN for its real owner (a wrong or shared verification) and returns the
   * account to phone level. Four-eyes (DUAL_APPROVAL). Records stay for the audit trail, marked REVOKED_BY_REVIEW.
   */
  'identity.revoke': { perm: 'kyc.review', sensitive: true, run: async (c) => {
    const id = await customerOnly(c.p.userId);
    const u = await get(client.models.User, id);
    if (u.kycTier === 'BUSINESS') fail('BUSINESS_VERIFIED', 'This account is business-verified. Use “Remove business verification” first.');
    // Email and phone claims share the table; only the ID-number claims are freed here.
    const claims = (await listAll<any>(nextToken => client.models.IdentityClaim.list({ filter: { userId: { eq: id } }, limit: 500, nextToken }))).filter(cl => !isContactClaim(cl));
    const checks = await listAll<any>(nextToken => client.models.IdentityVerification.identityVerificationsByUser({ userId: id }, { nextToken }));
    const verified = checks.filter(r => r.status === 'VERIFIED');
    if (u.kycTier !== 'NIN' && !claims.length && !verified.length) fail('NOT_VERIFIED', 'This customer has no ID verification to remove.');
    for (const cl of claims) await client.models.IdentityClaim.delete({ id: cl.id });
    for (const r of checks.filter(r => ['VERIFIED', 'MANUAL_REVIEW'].includes(r.status))) await client.models.IdentityVerification.update({ id: r.id, status: 'FAILED', failureReason: 'REVOKED_BY_REVIEW', reviewedById: c.sub, reviewNote: c.reason });
    await refreshTrust(client, id, { kycTier: 'PHONE', legalFirstName: null, legalLastName: null, nameLocked: false, idType: null, ninVerifiedAt: null }, true);
    await createActivityRecord(client, id, 'AGREEMENT', 'ID verification removed', 'Our team removed your ID verification. Verify again in Profile to raise your account limit.', id);
    return { message: `ID verification removed. ${claims.length ? 'The ID number is free to verify again.' : ''}`.trim(), target: ['User', id],
      before: { kycTier: u.kycTier, claims: claims.length, verified: verified.length }, after: { kycTier: 'PHONE' } };
  } },
  /**
   * Removes a business verification that should not have been approved. The account goes back to the level its ID
   * verification gives it and the storefront loses the "Registered business" badge. Four-eyes (DUAL_APPROVAL).
   */
  'kyb.revoke': { perm: 'kyc.review', sensitive: true, run: async (c) => {
    const id = await customerOnly(c.p.userId);
    const u = await get(client.models.User, id);
    if (u.kycTier !== 'BUSINESS') fail('NOT_BUSINESS', 'This account is not business-verified.');
    const approved = (await listAll<any>(nextToken => client.models.BusinessVerification.businessVerificationsByUser({ userId: id }, { nextToken })))
      .filter(b => b.status === 'APPROVED' || KYB_WAITING.includes(b.status));
    const kycTier = u.ninVerifiedAt ? 'NIN' : 'PHONE';
    // The level drops first: if a later step fails, the customer is never left with a limit they should not have.
    await refreshTrust(client, id, { kycTier, businessName: null }, true);
    for (const b of approved) await client.models.BusinessVerification.update({ id: b.id, status: 'REJECTED', reviewedById: c.sub, reviewNote: c.reason });
    const { data: [s] } = await client.models.Storefront.storefrontByOwner({ ownerId: id });
    if (s?.isRegisteredBusiness) await client.models.Storefront.update({ id: s.id, isRegisteredBusiness: false });
    await createActivityRecord(client, id, 'AGREEMENT', 'Business verification removed', 'Our team removed your business verification, so your account limit is back to the level for your ID verification. You can apply again in Profile.', id);
    return { message: `Business verification removed. The account is back to ${kycTier === 'NIN' ? 'ID-verified' : 'phone'} level.`, target: ['User', id],
      before: { kycTier: 'BUSINESS', businessName: u.businessName ?? null, approved: approved.length }, after: { kycTier } };
  } },
  'exception.update': { perm: 'risk.manage', run: async (c) => {
    const ex = await get(client.models.ExceptionCase, c.p.id);
    // A case about a staff member (an insider-risk alert, or one on their own customer account) is reviewed by
    // someone else: they can't close it, change it, or take it on themselves.
    const assigneeId = c.p.assigneeId ?? c.sub;
    if (ex.userId && (ex.userId === c.sub || assigneeId === ex.userId)) fail('OWN_CASE', 'This case is about you or the person it would go to. Ask another team member to review it.');
    await client.models.ExceptionCase.update({ id: c.p.id, status: c.p.status, assigneeId, resolution: c.p.resolution });
    return { message: 'Case updated', target: ['ExceptionCase', c.p.id] };
  } },

  // ----- team -----
  'staff.invite': { perm: 'team.manage', sensitive: true, check: async c => checkTeamChange(c, 'staff.invite'), run: async (c) => {
    await checkTeamChange(c, 'staff.invite');
    const email = String(c.p.email ?? '').trim().toLowerCase();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email) || !c.p.name || !c.p.phone) fail('INVALID_INVITE', 'Name, work email and phone are required.');
    // Any country's mobile number in E.164 form; staff sign in with email + authenticator, so no SMS is needed.
    if (!/^\+[1-9]\d{7,14}$/.test(String(c.p.phone))) fail('INVALID_INVITE', 'Enter the phone with its country code, e.g. +1 551 326 0892 or +234 803 000 0000.');
    if (c.p.timeZone != null && !validTimeZone(c.p.timeZone)) fail('INVALID_INVITE', 'Choose a time zone such as America/New_York.');
    if (c.p.refundLimit != null && !validLimit(c.p.refundLimit)) fail('INVALID_INVITE', 'Enter the refund limit as an amount of 0 or more.');
    // Cognito emails a temporary password; staff sign in to the console and set their own password + TOTP.
    const r = await cognito.send(new AdminCreateUserCommand({
      UserPoolId: POOL(), Username: `staff-${crypto.randomUUID()}`, DesiredDeliveryMediums: ['EMAIL'],
      UserAttributes: [
        { Name: 'email', Value: email }, { Name: 'email_verified', Value: 'true' },
        { Name: 'phone_number', Value: c.p.phone }, { Name: 'given_name', Value: String(c.p.name).split(' ')[0] }, { Name: 'family_name', Value: String(c.p.name).split(' ').slice(1).join(' ') || '-' },
      ],
    }));
    const sub = r.User?.Attributes?.find(a => a.Name === 'sub')?.Value;
    const cognitoUsername = r.User?.Username!;
    if (!sub) fail('INVITE_FAILED', 'Cognito did not return a user id.');
    await cognito.send(new AdminAddUserToGroupCommand({ UserPoolId: POOL(), Username: cognitoUsername, GroupName: 'ADMIN' }));
    await cognito.send(new AdminAddUserToGroupCommand({ UserPoolId: POOL(), Username: cognitoUsername, GroupName: c.p.role }));
    await client.models.StaffMember.create({ id: sub!, email, name: c.p.name, role: c.p.role, status: 'ACTIVE', presence: 'OFFLINE', skills: c.p.skills ?? [], refundLimit: c.p.refundLimit ?? 0, shift: c.p.shift ?? '09:00–17:00', timeZone: validTimeZone(c.p.timeZone) ? c.p.timeZone : 'Africa/Lagos' });
    return { message: `Invite emailed to ${email} as ${c.p.role}`, target: ['StaffMember', sub!] };
  } },
  'staff.role.change': { perm: 'role.change', sensitive: true, check: async c => checkTeamChange(c, 'staff.role.change'), run: async (c) => {
    const s = await checkTeamChange(c, 'staff.role.change');
    const username = await uname(s.id);
    // The staff row changes first: if a later step fails, the row and the token disagree and every staff call is refused.
    const saved = await client.models.StaffMember.update({ id: s.id, role: c.p.role });
    if (saved.errors?.length || !saved.data) fail('UPDATE_FAILED', 'The role could not be saved. Try again.');
    await cognito.send(new AdminRemoveUserFromGroupCommand({ UserPoolId: POOL(), Username: username, GroupName: s.role }));
    await cognito.send(new AdminAddUserToGroupCommand({ UserPoolId: POOL(), Username: username, GroupName: c.p.role }));
    await cognito.send(new AdminUserGlobalSignOutCommand({ UserPoolId: POOL(), Username: username })); // new token = new groups
    return { message: `Role changed to ${c.p.role}`, target: ['StaffMember', s.id], before: { role: s.role }, after: { role: c.p.role } };
  } },
  'staff.update': { perm: 'team.manage', run: async (c) => {
    await checkStaffAction(c, 'staff.update');
    const allowed = ['skills', 'refundLimit', 'shift', 'timeZone'];
    const patch = Object.fromEntries(Object.entries(c.p).filter(([k]) => allowed.includes(k)));
    if ('refundLimit' in patch) {
      // A money limit is authority over customer funds: only a super admin sets it, and it is never cleared to "no limit".
      if (c.role !== 'SUPER_ADMIN') fail('FORBIDDEN', 'Only a super admin can change a refund limit.');
      if (!validLimit(patch.refundLimit)) fail('INVALID', 'Enter the refund limit as an amount of 0 or more.');
    }
    if ('timeZone' in patch && !validTimeZone(patch.timeZone)) fail('INVALID', 'Choose a time zone such as America/New_York.');
    if ('shift' in patch && !/^([01]\d|2[0-3]):[0-5]\d[–-]([01]\d|2[0-3]):[0-5]\d$/.test(String(patch.shift))) fail('INVALID', 'Enter the shift as HH:MM–HH:MM, e.g. 09:00–17:00.');
    await client.models.StaffMember.update({ id: c.p.staffId, ...patch });
    return { message: 'Updated', target: ['StaffMember', c.p.staffId], after: patch };
  } },
  'staff.permission.override': { perm: 'role.change', sensitive: true, check: async c => checkTeamChange(c, 'staff.permission.override'), run: async (c) => {
    const s = await checkTeamChange(c, 'staff.permission.override');
    const cur = typeof s.permissionOverrides === 'string' ? JSON.parse(s.permissionOverrides) : (s.permissionOverrides ?? {});
    // true gives it, false takes it away, null removes the override so the role decides again.
    const next = { ...cur, [c.p.permission]: c.p.value };
    if (c.p.value == null) delete next[c.p.permission];
    await client.models.StaffMember.update({ id: s.id, permissionOverrides: JSON.stringify(next) });
    return { message: 'Permission updated', target: ['StaffMember', s.id], before: cur, after: next };
  } },
  'staff.suspend': { perm: 'team.manage', sensitive: true, check: c => checkStaffAction(c, 'staff.suspend'), run: async (c) => {
    const staff = await checkStaffAction(c, 'staff.suspend');
    if (typeof c.p.suspend !== 'boolean') fail('INVALID_DECISION', 'Choose whether to suspend or reinstate this staff member.');
    if (staff.status !== (c.p.suspend ? 'ACTIVE' : 'SUSPENDED')) fail('NOT_AVAILABLE', 'This staff member’s status has changed. Refresh the staff list.');
    await client.models.StaffMember.update({ id: staff.id, status: c.p.suspend ? 'SUSPENDED' : 'ACTIVE' });
    await cognito.send(c.p.suspend ? new AdminDisableUserCommand({ UserPoolId: POOL(), Username: await uname(c.p.staffId) }) : new AdminEnableUserCommand({ UserPoolId: POOL(), Username: await uname(c.p.staffId) }));
    if (c.p.suspend) await cognito.send(new AdminUserGlobalSignOutCommand({ UserPoolId: POOL(), Username: await uname(c.p.staffId) }));
    return { message: c.p.suspend ? 'Suspended' : 'Reinstated', target: ['StaffMember', c.p.staffId] };
  } },
  'staff.deactivate': { perm: 'team.manage', sensitive: true, check: c => checkStaffAction(c, 'staff.deactivate'), run: async (c) => {
    await checkStaffAction(c, 'staff.deactivate');
    await client.models.StaffMember.update({ id: c.p.staffId, status: 'DEACTIVATED' });
    await cognito.send(new AdminDisableUserCommand({ UserPoolId: POOL(), Username: await uname(c.p.staffId) }));
    await cognito.send(new AdminUserGlobalSignOutCommand({ UserPoolId: POOL(), Username: await uname(c.p.staffId) }));
    // Reassign open disputes to the actor's queue
    const { data: open } = await client.models.Dispute.disputesByAssignee({ assigneeId: c.p.staffId });
    for (const d of open.filter(x => x.status !== 'RESOLVED')) await client.models.Dispute.update({ id: d.id, assigneeId: null, assigneeName: null });
    return { message: `Deactivated · ${open.length} disputes returned to queue`, target: ['StaffMember', c.p.staffId] };
  } },
  'support.createCase': { perm: 'support.reply', run: async (c) => {
    if (!can(c.role, 'customers.read', c.overrides)) fail('FORBIDDEN');
    const id = await createCustomerCase(client, c.sub, c.name, c.p);
    return { message: 'Support case created', data: { id }, target: ['SupportThread', id] };
  } },
  'scamReport.remove': { perm: 'support.reply', run: async (c) => {
    const { data: r } = await client.models.ScamReport.get({ id: c.p.id });
    if (!r) fail('NOT_FOUND');
    const removed = c.p.removed !== false;
    await client.models.ScamReport.update({ id: r.id, removedAt: removed ? new Date().toISOString() : null });
    return { message: removed ? 'Report removed. It no longer counts.' : 'Report restored.', target: ['ScamReport', r.id], before: { removed: !!r.removedAt }, after: { removed } };
  } },
  'question.hide': { perm: 'support.reply', run: async (c) => {
    const { data: q } = await client.models.ListingQuestion.get({ id: c.p.id });
    if (!q) fail('NOT_FOUND');
    const hidden = c.p.hidden !== false;
    await client.models.ListingQuestion.update({ id: q.id, hidden });
    return { message: hidden ? 'Question hidden from the shop page.' : 'Question shown again.', target: ['ListingQuestion', q.id], before: { hidden: !!q.hidden }, after: { hidden } };
  } },
  'support.reply': { perm: 'support.reply', run: async (c) => {
    if (typeof c.p.threadId === 'string' && c.p.threadId.startsWith('wa_')) {
      return new WhatsAppSupportStore().reply({ threadId: c.p.threadId, requestId: c.p.requestId ?? '',
        text: c.p.text ?? '', actor: c.sub, name: c.name.split(' ')[0], resolve: c.p.resolve === true });
    }
    const { data: t } = await client.models.SupportThread.get({ id: c.p.threadId });
    if (!t) fail('NOT_FOUND');
    if (t.channel === 'WHATSAPP') fail('INVALID_REQUEST', 'Use the WhatsApp conversation reply flow.');
    const repliedAt = new Date().toISOString();
    await client.models.SupportMessage.create({ threadId: t.id, sender: 'ADMIN', senderName: c.name.split(' ')[0], text: c.p.text, participants: t.participants, createdAt: repliedAt });
    // lastHumanReplyAt gives staff the conversation while they are active; Ava covers it once they go quiet.
    await client.models.SupportThread.update({ id: t.id, status: c.p.resolve ? 'RESOLVED' : 'HUMAN', assignedAdminId: c.sub, assignedAdminName: c.name, lastHumanReplyAt: repliedAt } as any);
    // The customer may have left the chat: tell them there is an answer waiting.
    try { await createActivityRecord(client, t.userId, 'AGREEMENT', 'Cleer support replied', 'Open Help in the app to read the reply and answer.', t.agreementId ?? undefined); }
    catch (e) { console.error('support reply notice failed', { threadId: t.id, e }); }
    return { message: c.p.resolve ? 'Replied and resolved' : 'Replied', target: ['SupportThread', t.id] };
  } },
  'support.resolve': { perm: 'support.reply', run: async (c) => {
    if (typeof c.p.threadId !== 'string' || !/^wa_[a-f0-9]{64}$/.test(c.p.threadId)) fail('INVALID_REQUEST');
    await new WhatsAppSupportStore().resolve(c.p.threadId, c.sub, c.name.split(' ')[0]);
    return { message: 'Conversation resolved. No WhatsApp message was sent.', target: ['SupportThread', c.p.threadId] };
  } },
};

/** A customer's data-request cases that staff have not closed yet. */
async function openExportCases(userId: string) {
  const cases: any[] = [];
  for (const status of ['OPEN', 'IN_PROGRESS'] as const)
    cases.push(...(await listAll<any>(nextToken => client.models.ExceptionCase.exceptionsByStatus({ status }, { nextToken }))).filter(e => e.kind === 'DATA_EXPORT' && e.userId === userId));
  return cases;
}

async function closeCancelException(agreementId: string, resolution: string) {
  const data = await listAll<any>(nextToken => client.models.ExceptionCase.list({ filter: { agreementId: { eq: agreementId }, kind: { eq: 'CANCEL_REVIEW' }, status: { ne: 'RESOLVED' } }, nextToken }));
  for (const e of data) await client.models.ExceptionCase.update({ id: e.id, status: 'RESOLVED', resolution });
}
