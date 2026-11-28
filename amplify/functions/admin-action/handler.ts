import { bookingNoShowReason, bookingNoShowAward } from '../shared/booking-no-show';
import { moveAfterDispute, restoredDisputeHold } from '../shared/dispute-holds';
import { createCustomerCase } from '../shared/customer-journey';
import { updateAgreementIfStatus } from '../shared/conditional-update';
import { WhatsAppSupportStore } from '../shared/whatsapp-support-store';
import { assessRiskCase, labelRiskOutcome, reviewRiskLabel } from '../shared/risk-learning';
import { listAll } from '../shared/list-all';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import { GetObjectCommand, PutObjectCommand, S3Client } from '@aws-sdk/client-s3';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { CognitoIdentityProviderClient, ListUsersCommand, AdminCreateUserCommand, AdminAddUserToGroupCommand, AdminRemoveUserFromGroupCommand, AdminUserGlobalSignOutCommand, AdminGetUserCommand, AdminDisableUserCommand, AdminEnableUserCommand } from '@aws-sdk/client-cognito-identity-provider';
import { Logger } from '@aws-lambda-powertools/logger';
import { env } from '$amplify/env/admin-action';
import type { Schema } from '../../data/resource';
import { caller, fail } from '../shared/auth.utils';
import { can, roleOf, DUAL_APPROVAL, type Permission, type Role } from '../shared/admin-permissions';
import { appendDeliveryEvent } from '../shared/proof-chain';
import { createActivityRecord } from '../shared/activity.utils';
import { promoteToNin } from '../shared/kyc.utils';
import { claimIdentity } from '../shared/identity-policy';
import { finalizeCancel, agreedCancelReason } from '../shared/cancel';
import { moveAgreement } from '../shared/agreement-state';
import { samePayload, useApproval } from '../shared/approvals';
import { refreshTrust } from '../shared/trust';
import { staffSecurity, enforceLinkedAccount, sourceIp, offShift, ipAllowed, JIT_PERMISSIONS, staffSessionKey, parseJson } from '../shared/staff-security';
import { requireReleaseAuthentication } from '../shared/release-auth';
import { createHash } from 'node:crypto';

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
const ROLES: Role[] = ['SUPER_ADMIN', 'SUPERVISOR', 'SUPPORT_AGENT', 'RISK_ANALYST', 'FINANCE_OPS'];

type Ctx = { sub: string; name: string; role: Role; overrides: any; permanent: any; staff: any; event: any; ip?: string; p: any; reason?: string | null };
type Def = { perm: Permission; sensitive?: boolean; run: (c: Ctx) => Promise<{ message: string; data?: any; target?: [string, string]; before?: any; after?: any; pendingApprovalId?: string }> };
const MONEY_ACTIONS = new Set(['dispute.decide', 'refund.issue', 'cancel.approve', 'fee.waive', 'payout.retry', 'payout.changeDestination', 'release.unblock', 'dataExport.fulfil']);

/**
 * adminAction(action, payload, reason). Every call: role check → (four-eyes if required) → run → audit log.
 * Reason is mandatory for sensitive actions.
 */
export const handler: Schema['adminAction']['functionHandler'] = async (event) => {
  const { sub, groups } = caller(event);
  const role = roleOf(groups);
  const { data: me } = await client.models.StaffMember.get({ id: sub });
  if (!role || !me || me.status !== 'ACTIVE') fail('FORBIDDEN', 'Staff account inactive.');
  await requireTotp(sub);
  let { action, reason } = event.arguments;
  let p = typeof event.arguments.payload === 'string' ? JSON.parse(event.arguments.payload) : (event.arguments.payload ?? {});
  if (action === 'approval.execute') {
    const { data: ap } = await client.models.ApprovalRequest.get({ id: p.id });
    if (!ap || ap.requestedById !== sub || ap.status !== 'APPROVED' || ap.expiresAt! <= new Date().toISOString()) fail('NOT_APPROVED');
    action = ap.action; reason = reason || ap.reason;
    p = { ...parseJson(ap.payload), approvalId: ap.id };
  }
  const def = ACTIONS[action];
  if (!def) fail('UNKNOWN_ACTION');
  const security = await staffSecurity(client, event, me, role);
  const { overrides, permanent, policy } = security;
  if (!can(role, def.perm, overrides)) fail('FORBIDDEN', `Your role (${role}) can’t ${action}.`);
  if (def.sensitive && !reason?.trim()) fail('REASON_REQUIRED', 'Add a reason — sensitive actions are audited.');
  const ctx: Ctx = { sub, name: me.name, role, overrides, permanent, staff: me, event, ip: sourceIp(event), p, reason };
  if (def.sensitive && policy.blockLinkedAccounts) await enforceLinkedAccount(client, me, action, p);
  if (MONEY_ACTIONS.has(action) && policy.requireMoneyReauth) {
    const { data: elevated } = await client.models.StaffElevation.get({ id: staffSessionKey(event) });
    if (!elevated || elevated.staffId !== sub || !Number.isFinite(Date.parse(elevated.expiresAt)) || Date.parse(elevated.expiresAt) <= Date.now()) fail('REAUTH_REQUIRED', 'Confirm your password and authenticator code in Access & security.');
  }
  const outsideShift = offShift(me.shift);
  if (def.sensitive) {
    const attempt = await client.models.AdminAuditLog.create({ actorId: sub, actorName: me.name, action: `attempt:${action}`, reason, sensitive: true, ip: ctx.ip, offShift: outsideShift, createdAt: new Date().toISOString() });
    if (attempt.errors?.length || !attempt.data) fail('AUDIT_FAILED');
    if (outsideShift && policy.alertOffShift) await client.models.ExceptionCase.create({ kind: 'INSIDER_RISK', severity: 'HIGH', status: 'OPEN', userId: sub, summary: `Sensitive staff action outside shift: ${action}`, suggestedAction: 'Review the staff audit log and confirm this access was expected.', createdAt: new Date().toISOString() });
  }

  // Refund limit per staff member
  if (action === 'dispute.decide' || action === 'refund.issue') {
    const agId = p.agreementId ?? (await client.models.Dispute.get({ id: p.disputeId })).data?.agreementId;
    const { data: a } = agId ? await client.models.Agreement.get({ id: agId }) : { data: null };
    if (a && me.refundLimit != null && a.amount > me.refundLimit && !p.approvalId) return queueApproval(ctx, action, p, `Amount ₦${a.amount.toLocaleString()} is above your ₦${me.refundLimit.toLocaleString()} limit`);
  }
  if (DUAL_APPROVAL.has(action) && !p.approvalId) return queueApproval(ctx, action, p, 'Requires a second admin');
  if (p.approvalId) {
    const { data: ap } = await client.models.ApprovalRequest.get({ id: p.approvalId });
    if (!ap || ap.status !== 'APPROVED' || ap.action !== action || ap.requestedById !== sub) fail('NOT_APPROVED', 'This approval is not valid for you.');
    if (ap!.expiresAt && ap!.expiresAt < new Date().toISOString()) fail('APPROVAL_EXPIRED', 'This approval has expired.');
    // Approval covers exactly what was reviewed, and can only be used once.
    if (!samePayload(ap!.payload, p)) fail('NOT_APPROVED', 'This approval was for a different request.');
    if (!(await useApproval(client, ap!.id))) fail('NOT_APPROVED', 'This approval has already been used.');
  }

  const out = await def.run(ctx);
  await client.models.AdminAuditLog.create({ actorId: sub, actorName: me.name, action, targetType: out.target?.[0], targetId: out.target?.[1], before: JSON.stringify(out.before ?? null), after: JSON.stringify(out.after ?? null), reason, sensitive: !!def.sensitive, createdAt: new Date().toISOString() });
  logger.info('admin action', { action, sub, target: out.target });
  return { ok: !out.pendingApprovalId, message: out.message, pendingApprovalId: out.pendingApprovalId, data: JSON.stringify(out.data ?? null) };
};

async function queueApproval(c: Ctx, action: string, payload: any, why: string) {
  const { data } = await client.models.ApprovalRequest.create({ requestedById: c.sub, requestedByName: c.name, action, payload: JSON.stringify(payload), reason: c.reason ?? why, status: 'PENDING', expiresAt: new Date(Date.now() + 24 * 3_600_000).toISOString(), createdAt: new Date().toISOString() });
  await client.models.AdminAuditLog.create({ actorId: c.sub, actorName: c.name, action: `approval.request:${action}`, targetType: 'ApprovalRequest', targetId: data!.id, reason: why, sensitive: true, createdAt: new Date().toISOString() });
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

const ACTIONS: Record<string, Def> = {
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
    if (grant.staffId !== c.sub && !can(c.role, 'team.manage', c.permanent)) fail('FORBIDDEN');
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
  'staff.linkCustomer': { perm: 'account.actions', sensitive: true, run: async c => {
    if (!can(c.role, 'team.manage', c.permanent) || c.p.staffId === c.sub) fail('FORBIDDEN');
    await get(client.models.User, c.p.userId); await get(client.models.StaffMember, c.p.staffId);
    await client.models.StaffMember.update({ id: c.p.staffId, customerUserId: c.p.userId });
    return { message: 'Employee customer account linked.', target: ['StaffMember', c.p.staffId] };
  } },
  // ----- approvals -----
  'approval.decide': { perm: 'team.manage', sensitive: true, run: async (c) => {
    if (typeof c.p.approve !== 'boolean') fail('INVALID_DECISION');
    const ap = await get(client.models.ApprovalRequest, c.p.id);
    if (ap.requestedById === c.sub) fail('SELF_APPROVAL', 'A different admin must approve this.');
    if (ap.status !== 'PENDING' || !Number.isFinite(Date.parse(ap.expiresAt)) || Date.parse(ap.expiresAt) <= Date.now()) fail('NOT_PENDING');
    if (c.p.approve) {
      if (ap.action === 'security.configure' && c.role !== 'SUPER_ADMIN') fail('FORBIDDEN');
      const requested = parseJson(ap.payload);
      const needed = ap.action === 'access.grant' ? requested.permission : ACTIONS[ap.action]?.perm;
      if (!needed || !can(c.role, needed, c.permanent)) fail('FORBIDDEN', 'You cannot approve access or actions you do not permanently hold.');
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
    if (v.status !== 'MANUAL_REVIEW') fail('NOT_IN_REVIEW');
    if (!v.adultVerified || !v.canonicalHash || !v.legalFirstName || !v.legalLastName || (v.livenessPassed !== true && (!Number.isFinite(v.livenessScore) || v.livenessScore < 0.8))) fail('REVERIFY_REQUIRED', 'The customer must repeat verification with age, identity-link and liveness evidence.');
    if (!(await claimIdentity(client, v.canonicalHash, v.userId))) fail('IDENTITY_IN_USE');
    await client.models.IdentityVerification.update({ id: v.id, status: 'VERIFIED', reviewedById: c.sub, reviewNote: c.reason });
    await promoteToNin(client, v.userId, v.legalFirstName, v.legalLastName);
    return { message: 'NIN approved · limit raised to ₦1m', target: ['User', v.userId] };
  } },
  'kyc.reject': { perm: 'kyc.review', sensitive: true, run: async (c) => {
    const v = await get(client.models.IdentityVerification, c.p.id);
    await client.models.IdentityVerification.update({ id: v.id, status: 'FAILED', failureReason: c.p.code ?? 'REJECTED_BY_REVIEW', reviewedById: c.sub, reviewNote: c.reason });
    await createActivityRecord(client, v.userId, 'AGREEMENT', 'NIN check not approved', c.p.userMessage ?? 'We couldn’t confirm your identity. Please try again with a clear selfie in good light.', v.userId);
    return { message: 'Rejected', target: ['User', v.userId] };
  } },
  'kyb.approve': { perm: 'kyc.review', sensitive: true, run: async (c) => {
    const b = await get(client.models.BusinessVerification, c.p.id);
    if (!b.registeredName || String(b.registryStatus ?? '').trim().toUpperCase() !== 'ACTIVE') fail('INACTIVE', 'The CAC record must be active before approval.');
    await client.models.BusinessVerification.update({ id: b.id, status: 'APPROVED', reviewedById: c.sub, reviewNote: c.reason });
    await refreshTrust(client, b.userId, { kycTier: 'BUSINESS', businessName: b.registeredName });
    const { data: [s] } = await client.models.Storefront.storefrontByOwner({ ownerId: b.userId });
    if (s) await client.models.Storefront.update({ id: s.id, isRegisteredBusiness: true });
    await createActivityRecord(client, b.userId, 'AGREEMENT', 'Business verified', 'Your “Registered business” badge is live. Account limit: ₦20,000,000.', b.userId);
    return { message: 'Business approved · limit raised to ₦20m', target: ['User', b.userId] };
  } },
  'kyb.reject': { perm: 'kyc.review', sensitive: true, run: async (c) => {
    const b = await get(client.models.BusinessVerification, c.p.id);
    await client.models.BusinessVerification.update({ id: b.id, status: 'REJECTED', reviewedById: c.sub, reviewNote: c.reason });
    await createActivityRecord(client, b.userId, 'AGREEMENT', 'Business verification not approved', c.p.userMessage ?? 'Your documents were unclear. Please upload your CAC certificate again.', b.userId);
    return { message: 'Rejected', target: ['User', b.userId] };
  } },

  // ----- accounts -----
  'user.freeze': { perm: 'account.actions', sensitive: true, run: async (c) => {
    const u = await get(client.models.User, c.p.userId);
    const username = await uname(u.id);
    await client.models.User.update({ id: u.id, accountStatus: 'FROZEN' });
    await cognito.send(new AdminDisableUserCommand({ UserPoolId: POOL(), Username: username }));
    await cognito.send(new AdminUserGlobalSignOutCommand({ UserPoolId: POOL(), Username: username }));
    return { message: 'Frozen and signed out everywhere', target: ['User', u.id], before: { accountStatus: u.accountStatus }, after: { accountStatus: 'FROZEN' } };
  } },
  'user.unfreeze': { perm: 'account.actions', sensitive: true, run: async (c) => {
    await cognito.send(new AdminEnableUserCommand({ UserPoolId: POOL(), Username: await uname(c.p.userId) }));
    await client.models.User.update({ id: c.p.userId, accountStatus: 'ACTIVE' });
    return { message: 'Unfrozen', target: ['User', c.p.userId] };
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
  'user.signOutAll': { perm: 'account.actions', sensitive: true, run: async (c) => {
    await cognito.send(new AdminUserGlobalSignOutCommand({ UserPoolId: POOL(), Username: await uname(c.p.userId) }));
    return { message: 'All sessions ended', target: ['User', c.p.userId] };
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
    if (d.status === 'RESOLVED') fail('ALREADY_DECIDED');
    const bookingClaim = d.reason === bookingNoShowReason;
    const { decision } = c.p;
    let splitPercentToSeller = decision === 'SPLIT' ? Math.min(90, Math.max(10, Math.round(Number(c.p.splitPercentToSeller ?? 50)))) : undefined;
    if (!['RELEASE_TO_SELLER', 'REFUND_BUYER', 'SPLIT'].includes(decision)) fail('INVALID_DECISION');
    const now = new Date().toISOString();
    const status = decision === 'REFUND_BUYER' ? 'CANCELLED' : 'PROCESSING_RELEASE';
    const current = await get(client.models.Agreement, d.agreementId);
    if (bookingClaim) splitPercentToSeller = bookingNoShowAward(current, d.raisedById, decision);
    if (decision !== 'RELEASE_TO_SELLER' && current.collaboratorPayoutPlan && current.settlementRevision) {
      const payouts = await listAll<any>(nextToken => client.models.Payout.list({ filter: { agreementId: { eq: current.id } }, nextToken }));
      if (payouts.some(p => p.payeeId && ['PENDING', 'SUCCESSFUL'].includes(p.status))) {
        fail('PAYOUT_REVIEW_REQUIRED', 'A split payout has started. Ask finance to reconcile the transfers before deciding the refund.');
      }
    }
    if (!(await moveAfterDispute(client, current, status, { statusReason: decision === 'SPLIT' ? `SPLIT:${splitPercentToSeller}` : `DISPUTE:${decision}`, ...(decision === 'REFUND_BUYER' ? { cancelReason: c.p.prohibited ? 'PROHIBITED' : 'DISPUTE_BUYER', cancelledAt: now } : {}), ...restoredDisputeHold(current, d), activeDisputeId: null, pendingDispute: null, releaseEligibleAt: now }, c.sub))) fail('CHANGED', 'This agreement changed. Refresh and check it again.');
    await client.models.Dispute.update({ id: d.id, status: 'RESOLVED', stage: 'DECIDED', decision, splitPercentToSeller, decisionNote: c.reason, decidedById: c.sub, decidedAt: now, lastUpdatedBy: c.sub });
    // RELEASE → process-payouts; REFUND → process-refund (CANCELLED). SPLIT: see HANDOFF (partial refund + partial payout).
    if (decision !== 'REFUND_BUYER') {
      const { data: a } = await client.models.Agreement.get({ id: d.agreementId });
      // Seller won → recompute trust in log-agreement-status; buyer lost a dispute they raised:
      if (a?.senderId && d.raisedById === a.senderId) { const { data: u } = await client.models.User.get({ id: a.senderId }); if (u) await refreshTrust(client, u.id, { lostDisputes: (u.lostDisputes ?? 0) + 1 }); }
    } else {
      const { data: a } = await client.models.Agreement.get({ id: d.agreementId });
      if (a?.recipientId) { const { data: u } = await client.models.User.get({ id: a.recipientId }); if (u) await refreshTrust(client, u.id, { lostDisputes: (u.lostDisputes ?? 0) + 1 }); }
    }
    await client.models.DisputeMessage.create({ disputeId: d.id, senderId: c.sub, senderRole: 'ADMIN', senderName: 'Cleer resolution team', body: c.p.publicNote ?? `Decision: ${decision.replace(/_/g, ' ').toLowerCase()}.`, participants: d.participants, createdAt: now });
    for (const uid of d.participants ?? []) await createActivityRecord(client, uid, 'DISPUTE', 'Dispute decided', c.p.publicNote ?? 'Open the agreement to see the decision.', d.agreementId);
    return { message: 'Decision recorded', target: ['Dispute', d.id], after: { decision, splitPercentToSeller } };
  } },

  // ----- money -----
  /** v7: reason decides fee handling. p.reason: 'PROHIBITED' | 'SELLER_NO_DELIVERY' | 'ADMIN' (+ feeToBuyer, recoverFromSeller). */
  'refund.issue': { perm: 'refund.issue', sensitive: true, run: async (c) => {
    const a = await get(client.models.Agreement, c.p.agreementId);
    if (!['AWAITING_RECIPIENT', 'FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'DISPUTED', 'CANCELLED', 'REJECTED'].includes(a.status!)) fail('NOT_REFUNDABLE', `Agreement is ${a.status}`);
    const reason = ['PROHIBITED', 'SELLER_NO_DELIVERY'].includes(c.p.reason) ? c.p.reason : 'ADMIN';
    const requestedAt = new Date().toISOString();
    const moved = await updateAgreementIfStatus(client, { id: a.id, status: a.status === 'REJECTED' ? 'REJECTED' : 'CANCELLED', statusReason: `CANCEL:${reason}`, cancelReason: reason, cancelledAt: a.cancelledAt ?? requestedAt, refundRequestedAt: requestedAt,
      adminFeeToBuyer: reason === 'ADMIN' ? !!c.p.feeToBuyer : null, adminRecoverFee: reason === 'ADMIN' ? !!c.p.recoverFromSeller : null, autoReleaseBlocked: false, lastUpdatedBy: c.sub }, a.status!);
    if (!moved) fail('CHANGED', 'This agreement changed. Refresh before requesting a refund.');
    return { message: 'Refund started', target: ['Agreement', a.id], after: { reason, feeToBuyer: c.p.feeToBuyer, recoverFromSeller: c.p.recoverFromSeller } };
  } },
  /** v7 · review queue for agreed cancellations above ₦50,000. */
  'cancel.approve': { perm: 'refund.issue', sensitive: true, run: async (c) => {
    const a = await get(client.models.Agreement, c.p.agreementId);
    if (a.cancelRequestStatus !== 'REVIEW') fail('NOT_IN_REVIEW');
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
  /** NDPA export: every record held about the user, as a file with a 7-day link for staff to send. */
  'dataExport.fulfil': { perm: 'data.export', sensitive: true, run: async (c) => {
    const r = await get(client.models.DataExportRequest, c.p.id);
    if (r.status === 'SENT') fail('ALREADY_SENT');
    const byUser = { filter: { or: [{ senderId: { eq: r.userId } }, { recipientId: { eq: r.userId } }, { initiatorId: { eq: r.userId } }] } };
    const [user, agreements, transactions, disputes, activities, destinations, verifications] = await Promise.all([
      client.models.User.get({ id: r.userId }),
      listAll<any>((nextToken) => client.models.Agreement.list({ ...byUser, nextToken })),
      listAll<any>((nextToken) => client.models.Transaction.list({ filter: { owner: { eq: r.userId } } as any, nextToken })),
      listAll<any>((nextToken) => client.models.Dispute.list({ filter: { raisedById: { eq: r.userId } }, nextToken })),
      listAll<any>((nextToken) => client.models.Activity.list({ filter: { userId: { eq: r.userId } }, nextToken })),
      listAll<any>((nextToken) => client.models.PayoutDestination.list({ filter: { userId: { eq: r.userId } }, nextToken })),
      listAll<any>((nextToken) => client.models.IdentityVerification.list({ filter: { userId: { eq: r.userId } }, nextToken })),
    ]);
    const key = `exports/${r.userId}/${r.id}.json`;
    const s3 = new S3Client({});
    await s3.send(new PutObjectCommand({ Bucket: process.env.VAULT_BUCKET!, Key: key, ContentType: 'application/json',
      Body: JSON.stringify({ exportedAt: new Date().toISOString(), user: user.data, agreements, transactions, disputes, activities, payoutAccounts: destinations, identityChecks: verifications.map(({ ninHash, selfieKey, ...v }) => v) }, null, 2) }));
    await client.models.DataExportRequest.update({ id: r.id, status: 'SENT', fileKey: key, sentAt: new Date().toISOString() });
    return { message: 'Export ready. Send this link to the user within 72 hours of their request.', target: ['DataExportRequest', r.id],
      data: { url: await getSignedUrl(s3, new GetObjectCommand({ Bucket: process.env.VAULT_BUCKET!, Key: key }), { expiresIn: 604_800 }) } };
  } },
  'fee.waive': { perm: 'refund.issue', sensitive: true, run: async (c) => {
    const r = await get(client.models.FeeRecovery, c.p.id);
    if (r.status !== 'OPEN') fail('NOT_OPEN');
    await client.models.FeeRecovery.update({ id: r.id, status: 'WAIVED', waivedById: c.sub });
    return { message: 'Fee recovery waived', target: ['FeeRecovery', r.id] };
  } },
  /** Clears the payout hold set by process-payouts after 3 failures or a name mismatch; gives 3 more attempts. */
  'payout.retry': { perm: 'payout.retry', sensitive: true, run: async (c) => {
    const a = await get(client.models.Agreement, c.p.agreementId);
    if (a.status !== 'PROCESSING_RELEASE') fail('NOT_PROCESSING', 'This agreement is not waiting for a payout.');
    const { data: payouts } = await client.models.Payout.list({ filter: { agreementId: { eq: a.id } } });
    await client.models.Agreement.update({ id: a.id, payoutHold: false, payoutHoldReason: null, payoutAttemptsBase: payouts.filter(x => x.status === 'FAILED').length, lastUpdatedBy: c.sub });
    return { message: 'Payout queued — the next 5-minute sweep will retry', target: ['Agreement', a.id] };
  } },
  'payout.changeDestination': { perm: 'payout.retry', sensitive: true, run: async (c) => {
    const a = await get(client.models.Agreement, c.p.agreementId);
    const { data: d } = await client.models.PayoutDestination.get({ accountNumber: c.p.accountNumber, bankCode: c.p.bankCode });
    if (!d || d.userId !== a.recipientId) fail('INVALID_DESTINATION', 'The account must belong to the seller.');
    await client.models.Agreement.update({ id: a.id, recipientAccountNumber: d.accountNumber, recipientBankCode: d.bankCode, payoutHold: false, payoutHoldReason: null, lastUpdatedBy: c.sub });
    return { message: 'Payout account updated', target: ['Agreement', a.id], before: { acct: a.recipientAccountNumber }, after: { acct: d.accountNumber } };
  } },
  'release.unblock': { perm: 'dispute.decide', sensitive: true, run: async (c) => {
    await client.models.Agreement.update({ id: c.p.agreementId, autoReleaseBlocked: false, autoReleaseBlockReason: null, releaseEligibleAt: new Date().toISOString(), lastUpdatedBy: c.sub });
    return { message: 'Auto-release unblocked', target: ['Agreement', c.p.agreementId] };
  } },

  // ----- deliveries -----
  'delivery.note': { perm: 'delivery.manage', run: async (c) => {
    const s = await get(client.models.Shipment, c.p.shipmentId);
    await appendDeliveryEvent(client, s, { type: 'ADMIN_NOTE', source: 'ADMIN', actorId: c.sub, note: c.p.note });
    return { message: 'Note added to proof chain', target: ['Shipment', s.id] };
  } },
  'delivery.parkConfirm': { perm: 'delivery.manage', run: async (c) => {
    const s = await get(client.models.Shipment, c.p.shipmentId);
    await client.models.Shipment.update({ id: s.id, status: 'AT_PARK' });
    await appendDeliveryEvent(client, s, { type: 'AT_PARK', source: 'PARK_OFFICE', actorId: c.sub, note: `Confirmed by phone with ${c.p.officeName ?? 'park office'}` });
    return { message: 'Park arrival recorded', target: ['Shipment', s.id] };
  } },

  // ----- exceptions -----
  /** Lifts an identity-verification lock (5 failures in 7 days). Earlier attempts stop counting from this moment. */
  'identity.unlock': { perm: 'risk.manage', sensitive: true, run: async (c) => {
    const lock = (await client.models.IdentityLock.get({ id: c.p.userId })).data;
    if (!lock?.lockedAt || (lock.unlockedAt && lock.unlockedAt >= lock.lockedAt)) fail('NOT_LOCKED', 'This account is not locked.');
    await client.models.IdentityLock.update({ id: lock.id, unlockedAt: new Date().toISOString(), unlockedBy: c.sub });
    return { message: 'Identity verification unlocked', target: ['User', lock.id] };
  } },
  'exception.update': { perm: 'risk.manage', run: async (c) => {
    await client.models.ExceptionCase.update({ id: c.p.id, status: c.p.status, assigneeId: c.p.assigneeId ?? c.sub, resolution: c.p.resolution });
    return { message: 'Case updated', target: ['ExceptionCase', c.p.id] };
  } },

  // ----- team -----
  'staff.invite': { perm: 'team.manage', sensitive: true, run: async (c) => {
    if (!ROLES.includes(c.p.role)) fail('INVALID_ROLE');
    if (c.p.role === 'SUPER_ADMIN' && c.role !== 'SUPER_ADMIN') fail('FORBIDDEN');
    const email = String(c.p.email ?? '').trim().toLowerCase();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email) || !c.p.name || !c.p.phone) fail('INVALID_INVITE', 'Name, work email and phone are required.');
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
    await client.models.StaffMember.create({ id: sub!, email, name: c.p.name, role: c.p.role, status: 'ACTIVE', presence: 'OFFLINE', skills: c.p.skills ?? [], refundLimit: c.p.refundLimit ?? 0, shift: c.p.shift ?? '09:00–17:00' });
    return { message: `Invite emailed to ${email} as ${c.p.role}`, target: ['StaffMember', sub!] };
  } },
  'staff.role.change': { perm: 'role.change', sensitive: true, run: async (c) => {
    notSelf(c, c.p.id ?? c.p.staffId ?? c.p.userId ?? c.p.sub);
    const s = await get(client.models.StaffMember, c.p.staffId);
    if (s.id === c.sub) fail('SELF_CHANGE');
    if (!ROLES.includes(c.p.role)) fail('INVALID_ROLE');
    await cognito.send(new AdminRemoveUserFromGroupCommand({ UserPoolId: POOL(), Username: await uname(s.id), GroupName: s.role }));
    await cognito.send(new AdminAddUserToGroupCommand({ UserPoolId: POOL(), Username: await uname(s.id), GroupName: c.p.role }));
    await cognito.send(new AdminUserGlobalSignOutCommand({ UserPoolId: POOL(), Username: s.id })); // new token = new groups
    await client.models.StaffMember.update({ id: s.id, role: c.p.role });
    return { message: `Role changed to ${c.p.role}`, target: ['StaffMember', s.id], before: { role: s.role }, after: { role: c.p.role } };
  } },
  'staff.update': { perm: 'team.manage', run: async (c) => {
    notSelf(c, c.p.id ?? c.p.staffId ?? c.p.userId ?? c.p.sub);
    const allowed = ['skills', 'refundLimit', 'shift'];
    const patch = Object.fromEntries(Object.entries(c.p).filter(([k]) => allowed.includes(k)));
    await client.models.StaffMember.update({ id: c.p.staffId, ...patch });
    return { message: 'Updated', target: ['StaffMember', c.p.staffId], after: patch };
  } },
  'staff.permission.override': { perm: 'role.change', sensitive: true, run: async (c) => {
    notSelf(c, c.p.id ?? c.p.staffId ?? c.p.userId ?? c.p.sub);
    const s = await get(client.models.StaffMember, c.p.staffId);
    const cur = typeof s.permissionOverrides === 'string' ? JSON.parse(s.permissionOverrides) : (s.permissionOverrides ?? {});
    const next = { ...cur, [c.p.permission]: c.p.value };
    await client.models.StaffMember.update({ id: s.id, permissionOverrides: JSON.stringify(next) });
    return { message: 'Permission updated', target: ['StaffMember', s.id], before: cur, after: next };
  } },
  'staff.suspend': { perm: 'team.manage', sensitive: true, run: async (c) => {
    notSelf(c, c.p.id ?? c.p.staffId ?? c.p.userId ?? c.p.sub);
    if (c.p.staffId === c.sub) fail('SELF_CHANGE');
    await client.models.StaffMember.update({ id: c.p.staffId, status: c.p.suspend ? 'SUSPENDED' : 'ACTIVE' });
    await cognito.send(c.p.suspend ? new AdminDisableUserCommand({ UserPoolId: POOL(), Username: await uname(c.p.staffId) }) : new AdminEnableUserCommand({ UserPoolId: POOL(), Username: await uname(c.p.staffId) }));
    if (c.p.suspend) await cognito.send(new AdminUserGlobalSignOutCommand({ UserPoolId: POOL(), Username: await uname(c.p.staffId) }));
    return { message: c.p.suspend ? 'Suspended' : 'Reinstated', target: ['StaffMember', c.p.staffId] };
  } },
  'staff.deactivate': { perm: 'team.manage', sensitive: true, run: async (c) => {
    notSelf(c, c.p.id ?? c.p.staffId ?? c.p.userId ?? c.p.sub);
    if (c.p.staffId === c.sub) fail('SELF_CHANGE');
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
    return { message: c.p.resolve ? 'Replied and resolved' : 'Replied', target: ['SupportThread', t.id] };
  } },
  'support.resolve': { perm: 'support.reply', run: async (c) => {
    if (typeof c.p.threadId !== 'string' || !/^wa_[a-f0-9]{64}$/.test(c.p.threadId)) fail('INVALID_REQUEST');
    await new WhatsAppSupportStore().resolve(c.p.threadId, c.sub, c.name.split(' ')[0]);
    return { message: 'Conversation resolved. No WhatsApp message was sent.', target: ['SupportThread', c.p.threadId] };
  } },
};

async function closeCancelException(agreementId: string, resolution: string) {
  const { data } = await client.models.ExceptionCase.list({ filter: { agreementId: { eq: agreementId }, kind: { eq: 'CANCEL_REVIEW' }, status: { ne: 'RESOLVED' } } });
  for (const e of data) await client.models.ExceptionCase.update({ id: e.id, status: 'RESOLVED', resolution });
}
