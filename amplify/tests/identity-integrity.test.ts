import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { FakeDb } from '../test-support/fake-backend';
import { redactAdmin } from '../functions/shared/admin-redaction';
import { BULK_LIMIT, deviceClusters, legacyAccounts, bulkNeedsSecondAdmin } from '../functions/shared/identity-integrity';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();

(CognitoIdentityProviderClient.prototype as any).send = async (command: any) => {
  const name = command.constructor.name;
  if (name === 'ListUsersCommand') return { Users: [{ Username: `login-${/sub = "(.+)"/.exec(command.input.Filter)![1]}` }] };
  if (name === 'AdminGetUserCommand') return { UserMFASettingList: ['SOFTWARE_TOKEN_MFA'] };
  return {};
};
process.env.USER_POOL_ID = 'pool';

const { handler } = await import('../functions/admin-action/handler');
const act = async (action: string, role: string, payload: unknown = {}, sub = 'staff') => (handler as any)({
  identity: { sub, groups: [role], claims: { jti: 'session' } }, arguments: { action, payload: JSON.stringify(payload), reason: 'Checked each case' },
});
const audit = (action: string) => db.rows('AdminAuditLog').filter((r: any) => r.action === action);

beforeEach(() => {
  db.tables.clear();
  db.seed('StaffMember', { id: 'staff', name: 'Staff', status: 'ACTIVE', shift: '00:00–00:00' });
  db.seed('StaffMember', { id: 'boss', name: 'Boss', status: 'ACTIVE', shift: '00:00–00:00' });
  db.seed('StaffSecurityPolicy', { id: 'default', requireMoneyReauth: false, blockLinkedAccounts: false, alertOffShift: false });
});

const waiting = (id: string, userId: string) => db.seed('IdentityVerification', { id, userId, status: 'MANUAL_REVIEW', idType: 'NIN' });

test('rejecting several ID checks checks and audit-logs each one, and one stale case does not stop the rest', async () => {
  waiting('v1', 'u1'); waiting('v2', 'u2');
  db.seed('IdentityVerification', { id: 'v3', userId: 'u3', status: 'VERIFIED' });
  const out = await act('identity.bulk', 'RISK_ANALYST', { action: 'kyc.reject', ids: ['v1', 'v2', 'v3'] });
  assert.equal(out.ok, true);
  assert.deepEqual(JSON.parse(out.data).done, ['v1', 'v2']);
  assert.equal(JSON.parse(out.data).failed[0].id, 'v3');
  assert.equal(db.table('IdentityVerification').get('v1')!.status, 'FAILED');
  assert.equal(db.table('IdentityVerification').get('v2')!.reviewNote, 'Checked each case');
  assert.equal(db.table('IdentityVerification').get('v3')!.status, 'VERIFIED');
  // One row per case, with the same reason, plus one for the batch itself.
  assert.deepEqual(audit('kyc.reject').map((r: any) => r.targetId).sort(), ['u1', 'u2']);
  assert.ok(audit('kyc.reject').every((r: any) => r.reason === 'Checked each case' && r.actorId === 'staff'));
  assert.deepEqual(audit('failed:kyc.reject').map((r: any) => r.targetId), ['v3']);
  assert.equal(audit('identity.bulk').length, 1);
});

test('staff without the permission are refused, and the refusal is logged', async () => {
  waiting('v1', 'u1');
  await assert.rejects(act('identity.bulk', 'SUPPORT_AGENT', { action: 'kyc.reject', ids: ['v1'] }), /FORBIDDEN/);
  await assert.rejects(act('identity.bulk', 'FINANCE_OPS', { action: 'kyc.reject', ids: ['v1'] }), /FORBIDDEN/);
  assert.equal(audit('denied:identity.bulk').length, 2);
  // Holding kyc.review is not enough for a decision that needs another permission: freezing needs account.actions.
  db.seed('StaffMember', { id: 'staff', name: 'Staff', status: 'ACTIVE', shift: '00:00–00:00', permissionOverrides: JSON.stringify({ 'account.actions': false }) });
  db.seed('User', { id: 'u1', accountStatus: 'ACTIVE' });
  await assert.rejects(act('identity.bulk', 'RISK_ANALYST', { action: 'user.freeze', ids: ['u1'] }), /FORBIDDEN/);
  assert.equal(db.table('User').get('u1')!.accountStatus, 'ACTIVE');
  assert.equal(audit('denied:user.freeze').length, 1);
  assert.equal(db.table('IdentityVerification').get('v1')!.status, 'MANUAL_REVIEW');
});

test('a batch is capped, must name known cases, and may not approve IDs', async () => {
  const ids = Array.from({ length: BULK_LIMIT + 1 }, (_, i) => `v${i}`);
  ids.forEach((id, i) => waiting(id, `u${i}`));
  await assert.rejects(act('identity.bulk', 'RISK_ANALYST', { action: 'kyc.reject', ids }), /TOO_MANY/);
  assert.ok(db.rows('IdentityVerification').every((r: any) => r.status === 'MANUAL_REVIEW'));
  assert.equal(audit('kyc.reject').length, 0);
  // Repeated ids count once, so exactly the cap is allowed.
  const capped = await act('identity.bulk', 'RISK_ANALYST', { action: 'kyc.reject', ids: [...ids.slice(0, BULK_LIMIT), ids[0]] });
  assert.equal(JSON.parse(capped.data).done.length, BULK_LIMIT);
  await assert.rejects(act('identity.bulk', 'RISK_ANALYST', { action: 'kyc.approve', ids: ['v25'] }), /INVALID/);
  await assert.rejects(act('identity.bulk', 'RISK_ANALYST', { action: 'kyc.reject', ids: [] }), /INVALID/);
  await assert.rejects(act('identity.bulk', 'RISK_ANALYST', { action: 'kyc.reject', ids: ['../x'] }), /INVALID/);
});

test('unlocking several customers needs a second admin, exactly as unlocking one does', async () => {
  assert.equal(bulkNeedsSecondAdmin({ action: 'identity.unlock' }), true);
  assert.equal(bulkNeedsSecondAdmin({ action: 'kyc.reject' }), false);
  const lockedAt = new Date(Date.now() - 60_000).toISOString();
  db.seed('IdentityLock', { id: 'u1', lockedAt });
  db.seed('IdentityLock', { id: 'u2', lockedAt });
  const asked = await act('identity.bulk', 'RISK_ANALYST', { action: 'identity.unlock', ids: ['u1', 'u2'] });
  assert.equal(asked.ok, false);
  assert.ok(asked.pendingApprovalId);
  assert.equal(db.table('IdentityLock').get('u1')!.unlockedAt, undefined);
  // The requester cannot carry it out before a second admin approves.
  await assert.rejects(act('approval.execute', 'RISK_ANALYST', { id: asked.pendingApprovalId }), /NOT_APPROVED/);
  // Nor can an approval be reused for a different set of cases.
  await act('approval.decide', 'SUPER_ADMIN', { id: asked.pendingApprovalId, approve: true }, 'boss');
  await assert.rejects(act('identity.bulk', 'RISK_ANALYST', { action: 'identity.unlock', ids: ['u1', 'u2', 'u3'], approvalId: asked.pendingApprovalId }), /NOT_APPROVED/);
  const done = await act('approval.execute', 'RISK_ANALYST', { id: asked.pendingApprovalId });
  assert.equal(done.ok, true);
  assert.ok(db.table('IdentityLock').get('u1')!.unlockedAt);
  assert.ok(db.table('IdentityLock').get('u2')!.unlockedAt);
  assert.deepEqual(audit('identity.unlock').map((r: any) => r.targetId).sort(), ['u1', 'u2']);
  // Used once only.
  await assert.rejects(act('approval.execute', 'RISK_ANALYST', { id: asked.pendingApprovalId }), /NOT_APPROVED/);
});

test('accounts without a verified ID can be asked to verify; verified ones are skipped', async () => {
  db.seed('User', { id: 'old', kycTier: 'PHONE', accountStatus: 'ACTIVE' });
  db.seed('User', { id: 'done', kycTier: 'NIN', accountStatus: 'ACTIVE' });
  const out = await act('identity.bulk', 'SUPERVISOR', { action: 'identity.askReverify', ids: ['old', 'done'] });
  assert.deepEqual(JSON.parse(out.data).done, ['old']);
  assert.match(JSON.parse(out.data).failed[0].message, /already verified/);
  assert.deepEqual(db.rows('Activity').map((a: any) => [a.userId, a.heading]), [['old', 'Verify your ID to keep using Cleer']]);
  assert.deepEqual(audit('identity.askReverify').map((r: any) => r.targetId), ['old']);
});

test('the accounts that share a phone are frozen one by one, each logged', async () => {
  db.seed('User', { id: 'a', accountStatus: 'ACTIVE' });
  db.seed('User', { id: 'b', accountStatus: 'ACTIVE' });
  const out = await act('identity.bulk', 'RISK_ANALYST', { action: 'user.freeze', ids: ['a', 'b', 'staff'] });
  assert.deepEqual(JSON.parse(out.data).done, ['a', 'b']);
  assert.equal(db.table('User').get('a')!.accountStatus, 'FROZEN');
  // A staff login is never frozen from a customer case.
  assert.match(JSON.parse(out.data).failed[0].message, /Staff accounts/);
  assert.equal(audit('user.freeze').length, 2);
});

test('phone clusters and legacy accounts never expose the device hash, and hide names until revealed', () => {
  const old = '2025-01-01T00:00:00.000Z';
  const users = [
    { id: 'a', firstName: 'Ike', lastName: 'Okafor', phoneNumber: '+2348030000001', deviceInstallationHash: 'h1', kycTier: 'PHONE', createdAt: old },
    { id: 'b', firstName: 'Ike', lastName: 'Okafor', phoneNumber: '+2348030000002', deviceInstallationHash: 'h1', kycTier: 'NIN', createdAt: old },
    { id: 'c', firstName: 'Ada', lastName: 'Eze', deviceInstallationHash: 'h2', kycTier: 'NIN', createdAt: old },
    { id: 'staff', firstName: 'S', lastName: 'T', deviceInstallationHash: 'h2', kycTier: 'PHONE', createdAt: old },
    { id: 'closed', firstName: 'X', lastName: 'Y', kycTier: 'PHONE', accountStatus: 'CLOSED', createdAt: old },
    { id: 'new', firstName: 'N', lastName: 'W', kycTier: null, createdAt: new Date().toISOString() },
  ];
  const show = (u: any) => ({ id: u.id, firstName: u.firstName, lastName: u.lastName, phone: u.phoneNumber, tier: u.kycTier ?? 'PHONE' });
  const clusters = deviceClusters(users, new Set(['staff']), show);
  assert.equal(clusters.length, 1);
  assert.deepEqual(clusters[0].accounts.map((a: any) => a.id), ['a', 'b']);
  assert.equal(clusters[0].unverified, 1);
  assert.match(clusters[0].ref, /^[0-9A-F]{8}$/);
  const legacy = legacyAccounts(users, new Set(['staff']), show);
  assert.deepEqual(legacy.accounts.map((a: any) => a.id), ['a', 'new']);
  assert.equal(legacy.total, 2);
  assert.equal(legacy.dormant, 1);
  const masked = JSON.stringify(redactAdmin({ devices: clusters, legacy }, false));
  assert.doesNotMatch(masked, /h1|Okafor|8030000001/);
  assert.match(masked, /••••0001/);
});
