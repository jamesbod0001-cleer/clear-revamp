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
import { finalizeCancel, agreedCancelReason } from '../shared/cancel';
import { moveAgreement } from '../shared/agreement-state';
import { samePayload, useApproval } from '../shared/approvals';
import { refreshTrust } from '../shared/trust';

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

type Ctx = { sub: string; name: string; role: Role; overrides: any; p: any; reason?: string | null };
type Def = { perm: Permission; sensitive?: boolean; run: (c: Ctx) => Promise<{ message: string; data?: any; target?: [string, string]; before?: any; after?: any }> };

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
  const { action, reason } = event.arguments;
  const p = typeof event.arguments.payload === 'string' ? JSON.parse(event.arguments.payload) : (event.arguments.payload ?? {});
  const def = ACTIONS[action];
  if (!def) fail('UNKNOWN_ACTION');
  const overrides = typeof me.permissionOverrides === 'string' ? JSON.parse(me.permissionOverrides) : me.permissionOverrides;
  if (!can(role, def.perm, overrides)) fail('FORBIDDEN', `Your role (${role}) can’t ${action}.`);
  if (def.sensitive && !reason?.trim()) fail('REASON_REQUIRED', 'Add a reason — sensitive actions are audited.');
  const ctx: Ctx = { sub, name: me.name, role, overrides, p, reason };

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
  return { ok: true, message: out.message, data: JSON.stringify(out.data ?? null) };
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
  // ----- approvals -----
  'approval.decide': { perm: 'team.manage', sensitive: true, run: async (c) => {
    const ap = await get(client.models.ApprovalRequest, c.p.id);
    if (ap.requestedById === c.sub) fail('SELF_APPROVAL', 'A different admin must approve this.');
    if (ap.status !== 'PENDING' || ap.expiresAt < new Date().toISOString()) fail('NOT_PENDING');
    await client.models.ApprovalRequest.update({ id: ap.id, status: c.p.approve ? 'APPROVED' : 'REJECTED', decidedById: c.sub, decidedAt: new Date().toISOString() });
    return { message: c.p.approve ? 'Approved — the requester can now run it.' : 'Rejected', target: ['ApprovalRequest', ap.id] };
  } },

  // ----- KYC / KYB -----
  'kyc.approve': { perm: 'kyc.review', sensitive: true, run: async (c) => {
    const v = await get(client.models.IdentityVerification, c.p.id);
    if (v.status !== 'MANUAL_REVIEW') fail('NOT_IN_REVIEW');
    await client.models.IdentityVerification.update({ id: v.id, status: 'VERIFIED', reviewedById: c.sub, reviewNote: c.reason });
    await promoteToNin(client, v.userId, c.p.legalFirstName, c.p.legalLastName);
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
    await client.models.Dispute.update({ id: d.id, stage: 'AWAITING_INFO', lastUpdatedBy: c.sub });
    await client.models.DisputeMessage.create({ disputeId: d.id, senderId: c.sub, senderRole: 'ADMIN', senderName: 'Cleer resolution team', body: c.p.body, participants: d.participants, createdAt: new Date().toISOString() });
    for (const uid of c.p.to === 'BOTH' ? d.participants : [c.p.to]) await createActivityRecord(client, uid, 'DISPUTE', 'Cleer needs more information', c.p.body, d.agreementId);
    return { message: 'Request sent', target: ['Dispute', d.id] };
  } },
  'dispute.decide': { perm: 'dispute.decide', sensitive: true, run: async (c) => {
    const d = await get(client.models.Dispute, c.p.disputeId);
    if (d.status === 'RESOLVED') fail('ALREADY_DECIDED');
    const { decision } = c.p;
    const splitPercentToSeller = decision === 'SPLIT' ? Math.min(90, Math.max(10, Math.round(Number(c.p.splitPercentToSeller ?? 50)))) : undefined;
    if (!['RELEASE_TO_SELLER', 'REFUND_BUYER', 'SPLIT'].includes(decision)) fail('INVALID_DECISION');
    const now = new Date().toISOString();
    const status = decision === 'REFUND_BUYER' ? 'CANCELLED' : 'PROCESSING_RELEASE';
    const current = await get(client.models.Agreement, d.agreementId);
    if (!(await moveAgreement(client, current, status, { statusReason: decision === 'SPLIT' ? `SPLIT:${splitPercentToSeller}` : `DISPUTE:${decision}`, ...(decision === 'REFUND_BUYER' ? { cancelReason: c.p.prohibited ? 'PROHIBITED' : 'DISPUTE_BUYER', cancelledAt: now } : {}), autoReleaseBlocked: false, releaseEligibleAt: now }, c.sub))) fail('CHANGED', 'This agreement changed. Refresh and check it again.');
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
    if (!['AWAITING_RECIPIENT', 'FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'DISPUTED'].includes(a.status!)) fail('NOT_REFUNDABLE', `Agreement is ${a.status}`);
    const reason = ['PROHIBITED', 'SELLER_NO_DELIVERY'].includes(c.p.reason) ? c.p.reason : 'ADMIN';
    await client.models.Agreement.update({ id: a.id, status: 'CANCELLED', statusReason: `CANCEL:${reason}`, cancelReason: reason, cancelledAt: new Date().toISOString(),
      adminFeeToBuyer: reason === 'ADMIN' ? !!c.p.feeToBuyer : null, adminRecoverFee: reason === 'ADMIN' ? !!c.p.recoverFromSeller : null, autoReleaseBlocked: false, lastUpdatedBy: c.sub } as any);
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
    await client.models.Agreement.update({ id: a.id, cancelRequestStatus: 'REVIEW_REJECTED', autoReleaseBlocked: false, autoReleaseBlockReason: null, lastUpdatedBy: c.sub } as any);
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
  'support.reply': { perm: 'support.reply', run: async (c) => {
    const { data: t } = await client.models.SupportThread.get({ id: c.p.threadId });
    if (!t) fail('NOT_FOUND');
    await client.models.SupportMessage.create({ threadId: t.id, sender: 'ADMIN', senderName: c.name.split(' ')[0], text: c.p.text, participants: t.participants, createdAt: new Date().toISOString() });
    await client.models.SupportThread.update({ id: t.id, status: c.p.resolve ? 'RESOLVED' : 'HUMAN', assignedAdminId: c.sub, assignedAdminName: c.name });
    return { message: c.p.resolve ? 'Replied and resolved' : 'Replied', target: ['SupportThread', t.id] };
  } },
};

async function closeCancelException(agreementId: string, resolution: string) {
  const { data } = await client.models.ExceptionCase.list({ filter: { agreementId: { eq: agreementId }, kind: { eq: 'CANCEL_REVIEW' }, status: { ne: 'RESOLVED' } } });
  for (const e of data) await client.models.ExceptionCase.update({ id: e.id, status: 'RESOLVED', resolution });
}
