import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { FakeDb } from '../test-support/fake-backend';

// Staff act on staff by the same rank rule as role grants (shared/admin-permissions.ts staffActionProblem): only on
// people below their own role, a super admin only by a real super admin, and never on themselves. That covers
// suspending, reinstating, deactivating, changing someone's hours or linked customer account, and ending someone
// else's temporary access, both for whoever asks and for whoever approves.
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const cognitoCalls: { name: string; user?: string }[] = [];
(CognitoIdentityProviderClient.prototype as any).send = async (command: any) => {
  const name = command.constructor.name, input = command.input;
  cognitoCalls.push({ name, user: input.Username });
  if (name === 'ListUsersCommand') return { Users: [{ Username: `login-${/sub = "(.+)"/.exec(input.Filter)![1]}` }] };
  if (name === 'AdminGetUserCommand') return { UserMFASettingList: ['SOFTWARE_TOKEN_MFA'] };
  return {};
};
process.env.USER_POOL_ID = 'pool';
const { handler } = await import('../functions/admin-action/handler');

const row = (sub: string) => db.table('StaffMember').get(sub)!;
const act = (sub: string, action: string, payload: unknown) => (handler as any)({
  identity: { sub, groups: ['ADMIN', row(sub).role], claims: { jti: `session-${sub}` } },
  arguments: { action, payload: JSON.stringify(payload), reason: 'Agreed with the head of operations' },
});
const staff = (id: string, role: string, permissionOverrides: Record<string, boolean> = {}, status = 'ACTIVE') =>
  db.seed('StaffMember', { id, name: id, email: `${id}@cleer.test`, role, status, shift: '00:00–00:00', permissionOverrides: JSON.stringify(permissionOverrides) });
async function askApproveRun(requester: string, approver: string, action: string, payload: unknown) {
  const asked = await act(requester, action, payload);
  assert.ok(asked.pendingApprovalId, 'sent for a second admin');
  await act(approver, 'approval.decide', { id: asked.pendingApprovalId, approve: true });
  return act(requester, 'approval.execute', { id: asked.pendingApprovalId });
}
const disabled = (sub: string) => cognitoCalls.some(c => c.name === 'AdminDisableUserCommand' && c.user === `login-${sub}`);

beforeEach(() => {
  db.tables.clear();
  cognitoCalls.length = 0;
  db.seed('StaffSecurityPolicy', { id: 'default', requireMoneyReauth: false, blockLinkedAccounts: false, alertOffShift: false });
  staff('boss', 'SUPER_ADMIN');
  staff('boss2', 'SUPER_ADMIN');
  staff('boss3', 'SUPER_ADMIN');
  staff('ada', 'SUPERVISOR');
  staff('bayo', 'SUPERVISOR');
  staff('chi', 'SUPPORT_AGENT');
  staff('dami', 'SUPPORT_AGENT', { 'team.manage': true });
  staff('eze', 'FINANCE_OPS');
});

test('a supervisor cannot suspend, deactivate or change a fellow supervisor', async () => {
  await assert.rejects(act('ada', 'staff.suspend', { staffId: 'bayo', suspend: true }), /FORBIDDEN/);
  await assert.rejects(act('ada', 'staff.deactivate', { staffId: 'bayo' }), /FORBIDDEN/);
  await assert.rejects(act('ada', 'staff.update', { staffId: 'bayo', shift: '01:00–02:00' }), /FORBIDDEN/);
  await assert.rejects(act('ada', 'staff.linkCustomer', { staffId: 'bayo', userId: 'cust' }), /FORBIDDEN/);
  assert.equal(row('bayo').status, 'ACTIVE');
  assert.equal(row('bayo').shift, '00:00–00:00');
  assert.equal(disabled('bayo'), false);
  // Refused before a second admin is asked: nothing waits for an accomplice to approve.
  assert.equal(db.rows('ApprovalRequest').length, 0);
});

test('nor reinstate a supervisor someone above them suspended', async () => {
  staff('bayo', 'SUPERVISOR', {}, 'SUSPENDED');
  await assert.rejects(act('ada', 'staff.suspend', { staffId: 'bayo', suspend: false }), /FORBIDDEN/);
  assert.equal(db.rows('ApprovalRequest').length, 0);
});

test('a supervisor still manages the people below them', async () => {
  const done = await act('ada', 'staff.suspend', { staffId: 'chi', suspend: true });
  assert.equal(done.ok, true);
  assert.equal(row('chi').status, 'SUSPENDED');
  assert.equal((await act('ada', 'staff.update', { staffId: 'eze', shift: '08:00–16:00' })).ok, true);
  assert.equal(row('eze').shift, '08:00–16:00');
});

test('a team right given by an override reaches nobody at the holder’s own level', async () => {
  await assert.rejects(act('dami', 'staff.suspend', { staffId: 'chi', suspend: true }), /FORBIDDEN/);
  await assert.rejects(act('dami', 'staff.update', { staffId: 'eze', shift: '08:00–16:00' }), /FORBIDDEN/);
  assert.equal(row('chi').status, 'ACTIVE');
});

test('nobody below a real super admin acts on a super admin', async () => {
  await assert.rejects(act('ada', 'staff.suspend', { staffId: 'boss', suspend: true }), /FORBIDDEN/);
  await assert.rejects(act('ada', 'staff.deactivate', { staffId: 'boss' }), /FORBIDDEN/);
  // A super admin whose role-change right was taken away is not a real one for this.
  staff('weak', 'SUPER_ADMIN', { 'role.change': false });
  await assert.rejects(act('weak', 'staff.suspend', { staffId: 'boss', suspend: true }), /FORBIDDEN/);
  assert.equal(row('boss').status, 'ACTIVE');
});

test('suspending a super admin takes a second real super admin', async () => {
  const asked = await act('boss', 'staff.suspend', { staffId: 'boss2', suspend: true });
  assert.equal(asked.ok, false);
  assert.ok(asked.pendingApprovalId);
  assert.equal(row('boss2').status, 'ACTIVE');
  // A supervisor can't approve it, and neither can the super admin it is about.
  await assert.rejects(act('ada', 'approval.decide', { id: asked.pendingApprovalId, approve: true }), /FORBIDDEN/);
  await assert.rejects(act('boss2', 'approval.decide', { id: asked.pendingApprovalId, approve: true }), /SELF_CHANGE/);
  await act('boss3', 'approval.decide', { id: asked.pendingApprovalId, approve: true });
  const done = await act('boss', 'approval.execute', { id: asked.pendingApprovalId });
  assert.equal(done.ok, true);
  assert.equal(row('boss2').status, 'SUSPENDED');
  assert.equal(disabled('boss2'), true);
});

test('a super admin still suspends a supervisor alone, and deactivating one needs an approver who outranks them', async () => {
  assert.equal((await act('boss', 'staff.suspend', { staffId: 'ada', suspend: true })).ok, true);
  assert.equal(row('ada').status, 'SUSPENDED');
  const asked = await act('boss', 'staff.deactivate', { staffId: 'ada' });
  assert.ok(asked.pendingApprovalId);
  // bayo is ada's peer: approving is acting on her too.
  await assert.rejects(act('bayo', 'approval.decide', { id: asked.pendingApprovalId, approve: true }), /FORBIDDEN/);
  const done = await askApproveRun('boss', 'boss2', 'staff.deactivate', { staffId: 'ada' });
  assert.equal(done.ok, true);
  assert.equal(row('ada').status, 'DEACTIVATED');
});

test('nobody acts on themselves', async () => {
  for (const [action, payload] of [['staff.suspend', { suspend: true }], ['staff.deactivate', {}], ['staff.update', { shift: '01:00–02:00' }], ['staff.linkCustomer', { userId: 'cust' }]] as const) {
    await assert.rejects(act('boss', action, { staffId: 'boss', ...payload }), /SELF_CHANGE|FORBIDDEN/, action);
  }
  assert.equal(row('boss').status, 'ACTIVE');
});

test('temporary access is ended by its holder, or by someone who outranks them', async () => {
  const grant = (id: string, staffId: string) => db.seed('StaffAccessGrant', { id, staffId, permission: 'refund.issue', status: 'ACTIVE', approvedById: 'boss', expiresAt: new Date(Date.now() + 3_600_000).toISOString() });
  grant('g-bayo', 'bayo');
  grant('g-chi', 'chi');
  grant('g-ada', 'ada');
  await assert.rejects(act('ada', 'access.revoke', { id: 'g-bayo' }), /FORBIDDEN/);
  assert.equal(db.table('StaffAccessGrant').get('g-bayo')!.status, 'ACTIVE');
  assert.equal((await act('ada', 'access.revoke', { id: 'g-chi' })).ok, true);
  assert.equal((await act('ada', 'access.revoke', { id: 'g-ada' })).ok, true);
  assert.equal((await act('boss', 'access.revoke', { id: 'g-bayo' })).ok, true);
});
