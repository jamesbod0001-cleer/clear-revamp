import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { FakeDb } from '../test-support/fake-backend';

// Role-change rights given by an override must never add up to a super admin. A super admin is made only by a real
// super admin (by role, not by override) with a second real super admin approving; nobody gives a role above their
// own, rights from an override reach only roles below the holder's own, and nobody changes or approves their own access.
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const groupCalls: { name: string; group: string; user: string }[] = [];
(CognitoIdentityProviderClient.prototype as any).send = async (command: any) => {
  const name = command.constructor.name, input = command.input;
  if (name === 'ListUsersCommand') return { Users: [{ Username: `login-${/sub = "(.+)"/.exec(input.Filter)![1]}` }] };
  if (name === 'AdminGetUserCommand') return { UserMFASettingList: ['SOFTWARE_TOKEN_MFA'] };
  if (name === 'AdminCreateUserCommand') return { User: { Username: 'new-login', Attributes: [{ Name: 'sub', Value: 'new-staff' }] } };
  if (/Group/.test(name)) groupCalls.push({ name, group: input.GroupName, user: input.Username });
  return {};
};
process.env.USER_POOL_ID = 'pool';
const { handler } = await import('../functions/admin-action/handler');

const roleOf = (sub: string) => db.table('StaffMember').get(sub)!.role as string;
const act = (sub: string, action: string, payload: unknown) => (handler as any)({
  identity: { sub, groups: ['ADMIN', roleOf(sub)], claims: { jti: `session-${sub}` } },
  arguments: { action, payload: JSON.stringify(payload), reason: 'Team change agreed in the weekly review' },
});
const staff = (id: string, role: string, permissionOverrides: Record<string, boolean> = {}) =>
  db.seed('StaffMember', { id, name: id, email: `${id}@cleer.test`, role, status: 'ACTIVE', shift: '00:00–00:00', permissionOverrides: JSON.stringify(permissionOverrides) });
/** Ask, have `approver` approve, then carry it out, as the console does. */
async function askApproveRun(requester: string, approver: string, action: string, payload: unknown) {
  const asked = await act(requester, action, payload);
  assert.ok(asked.pendingApprovalId, 'sent for a second admin');
  await act(approver, 'approval.decide', { id: asked.pendingApprovalId, approve: true });
  return act(requester, 'approval.execute', { id: asked.pendingApprovalId });
}
const madeSuperAdmin = () => groupCalls.some(c => c.name === 'AdminAddUserToGroupCommand' && c.group === 'SUPER_ADMIN');

beforeEach(() => {
  db.tables.clear();
  groupCalls.length = 0;
  db.seed('StaffSecurityPolicy', { id: 'default', requireMoneyReauth: false, blockLinkedAccounts: false, alertOffShift: false });
  staff('boss', 'SUPER_ADMIN');
  staff('boss2', 'SUPER_ADMIN');
  // Two supervisors a super admin once trusted with changing roles, by override.
  staff('ada', 'SUPERVISOR', { 'role.change': true });
  staff('bayo', 'SUPERVISOR', { 'role.change': true });
  staff('chi', 'SUPPORT_AGENT');
});

test('two staff with role-change rights from an override cannot make one of them a super admin', async () => {
  // Asking is refused outright: nothing is queued for the accomplice to approve.
  await assert.rejects(act('ada', 'staff.role.change', { staffId: 'bayo', role: 'SUPER_ADMIN' }), /FORBIDDEN/);
  assert.equal(db.rows('ApprovalRequest').length, 0);
  // A request already on file (from before this rule) can't be approved by the accomplice, who is also its target...
  db.seed('ApprovalRequest', { id: 'old', requestedById: 'ada', requestedByName: 'ada', action: 'staff.role.change', payload: JSON.stringify({ staffId: 'bayo', role: 'SUPER_ADMIN' }),
    reason: 'x', status: 'PENDING', expiresAt: new Date(Date.now() + 3_600_000).toISOString() });
  await assert.rejects(act('bayo', 'approval.decide', { id: 'old', approve: true }), /FORBIDDEN|SELF_CHANGE/);
  // ...nor carried out if it somehow was approved.
  db.seed('ApprovalRequest', { id: 'old', requestedById: 'ada', requestedByName: 'ada', action: 'staff.role.change', payload: JSON.stringify({ staffId: 'bayo', role: 'SUPER_ADMIN' }),
    reason: 'x', status: 'APPROVED', decidedById: 'bayo', expiresAt: new Date(Date.now() + 3_600_000).toISOString() });
  await assert.rejects(act('ada', 'approval.execute', { id: 'old' }), /FORBIDDEN/);
  assert.equal(roleOf('bayo'), 'SUPERVISOR');
  assert.equal(madeSuperAdmin(), false);
});

test('nor by handing each other the role-change right itself', async () => {
  // Rights held only by override can't be passed on.
  await assert.rejects(act('ada', 'staff.permission.override', { staffId: 'chi', permission: 'role.change', value: true }), /FORBIDDEN/);
  // And nobody approves a change to their own access.
  const asked = await act('boss', 'staff.permission.override', { staffId: 'bayo', permission: 'refund.issue', value: false });
  await assert.rejects(act('bayo', 'approval.decide', { id: asked.pendingApprovalId, approve: true }), /SELF_CHANGE/);
});

test('rights from an override reach only roles below the holder’s own', async () => {
  // Not their own level, not above, and not someone at or above them.
  await assert.rejects(act('ada', 'staff.role.change', { staffId: 'chi', role: 'SUPERVISOR' }), /FORBIDDEN/);
  await assert.rejects(act('ada', 'staff.role.change', { staffId: 'bayo', role: 'SUPPORT_AGENT' }), /FORBIDDEN/);
  await assert.rejects(act('ada', 'staff.role.change', { staffId: 'boss2', role: 'FINANCE_OPS' }), /FORBIDDEN/);
  await assert.rejects(act('ada', 'staff.permission.override', { staffId: 'boss', permission: 'refund.issue', value: false }), /FORBIDDEN/);
  // Below them is fine, with a second admin.
  const done = await askApproveRun('ada', 'boss', 'staff.role.change', { staffId: 'chi', role: 'RISK_ANALYST' });
  assert.equal(done.ok, true);
  assert.equal(roleOf('chi'), 'RISK_ANALYST');
});

test('a super admin is made only by a real super admin, with a second real super admin approving', async () => {
  // An override holder may not approve it.
  const asked = await act('boss', 'staff.role.change', { staffId: 'chi', role: 'SUPER_ADMIN' });
  assert.ok(asked.pendingApprovalId);
  await assert.rejects(act('ada', 'approval.decide', { id: asked.pendingApprovalId, approve: true }), /FORBIDDEN/);
  // A super admin whose role-change right was taken away is not a real one for this.
  staff('boss3', 'SUPER_ADMIN', { 'role.change': false });
  await assert.rejects(act('boss3', 'approval.decide', { id: asked.pendingApprovalId, approve: true }), /FORBIDDEN/);
  assert.equal(madeSuperAdmin(), false);
  const done = await askApproveRun('boss', 'boss2', 'staff.role.change', { staffId: 'chi', role: 'SUPER_ADMIN' });
  assert.equal(done.ok, true);
  assert.equal(roleOf('chi'), 'SUPER_ADMIN');
  assert.equal(madeSuperAdmin(), true);
});

test('nobody changes their own role, even through someone else’s request', async () => {
  await assert.rejects(act('boss', 'staff.role.change', { staffId: 'boss', role: 'SUPPORT_AGENT' }), /SELF_CHANGE/);
  const asked = await act('boss', 'staff.role.change', { staffId: 'boss2', role: 'SUPERVISOR' });
  await assert.rejects(act('boss2', 'approval.decide', { id: asked.pendingApprovalId, approve: true }), /SELF_CHANGE/);
});

test('an invite gives no role above the inviter’s, and an override-granted team right only roles below theirs', async () => {
  staff('dami', 'SUPPORT_AGENT', { 'team.manage': true });
  for (const role of ['SUPER_ADMIN', 'SUPERVISOR', 'SUPPORT_AGENT']) {
    await assert.rejects(act('dami', 'staff.invite', { role, email: 'new@cleer.test', name: 'New Person', phone: '+2348030000000' }), /FORBIDDEN/, role);
  }
  await assert.rejects(act('ada', 'staff.invite', { role: 'SUPER_ADMIN', email: 'new@cleer.test', name: 'New Person', phone: '+2348030000000' }), /FORBIDDEN/);
  assert.equal(db.rows('ApprovalRequest').length, 0);
});
