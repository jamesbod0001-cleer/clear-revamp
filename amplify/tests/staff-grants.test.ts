import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// The console offers only the roles and permissions the signed-in staff member can really give. The team view says
// which, worked out by the same rules admin-action applies (shared/admin-permissions.ts), so the console never
// repeats them. admin-action still checks every request.
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/admin-query/handler');
const team = async (sub: string, params: unknown = {}) => JSON.parse(await (handler as any)({
  identity: { sub, groups: ['ADMIN', db.table('StaffMember').get(sub)!.role] }, arguments: { view: 'team', params: JSON.stringify(params) },
}));
const staff = (id: string, role: string, permissionOverrides: Record<string, boolean> = {}) =>
  db.seed('StaffMember', { id, name: id, email: `${id}@cleer.test`, role, status: 'ACTIVE', shift: '00:00–00:00', permissionOverrides: JSON.stringify(permissionOverrides) });
const grantsFor = (view: any, id: string) => view.staff.find((s: any) => s.id === id).grants;

beforeEach(() => {
  db.tables.clear();
  db.seed('StaffSecurityPolicy', { id: 'default', requireMoneyReauth: false, blockLinkedAccounts: false, alertOffShift: false });
  staff('boss', 'SUPER_ADMIN');
  staff('boss2', 'SUPER_ADMIN');
  staff('ada', 'SUPERVISOR', { 'role.change': true });
  staff('bayo', 'SUPERVISOR');
  staff('chi', 'SUPPORT_AGENT');
});

test('a super admin may invite any role and change anyone else', async () => {
  const view = await team('boss');
  assert.deepEqual(view.inviteRoles, ['SUPER_ADMIN', 'SUPERVISOR', 'SUPPORT_AGENT', 'RISK_ANALYST', 'FINANCE_OPS']);
  const other = grantsFor(view, 'boss2');
  assert.deepEqual(other.roles, ['SUPERVISOR', 'SUPPORT_AGENT', 'RISK_ANALYST', 'FINANCE_OPS']);
  assert.equal(other.permissions, true);
  assert.ok(other.give.includes('refund.issue'));
  assert.equal(other.manage, true);
  // Their own card offers nothing: another admin changes their access.
  assert.deepEqual(grantsFor(view, 'boss'), { roles: [], permissions: false, give: [], manage: false });
});

test('a supervisor invites up to their own role, and manages and re-roles only people below them', async () => {
  const view = await team('bayo');
  assert.deepEqual(view.inviteRoles, ['SUPERVISOR', 'SUPPORT_AGENT', 'RISK_ANALYST', 'FINANCE_OPS']);
  // No role-change right: no roles or permissions to offer anyone.
  assert.deepEqual(grantsFor(view, 'chi'), { roles: [], permissions: false, give: [], manage: true });
  assert.equal(grantsFor(view, 'ada').manage, false);
  assert.equal(grantsFor(view, 'boss').manage, false);
});

test('a role-change right from an override reaches only roles below the holder, and gives only what their role holds', async () => {
  const view = await team('ada');
  const chi = grantsFor(view, 'chi');
  assert.deepEqual(chi.roles, ['RISK_ANALYST', 'FINANCE_OPS']);
  assert.equal(chi.permissions, true);
  assert.ok(chi.give.includes('refund.issue'));
  assert.ok(!chi.give.includes('payout.retry'), 'a supervisor’s role does not hold payout.retry');
  assert.ok(!chi.give.includes('role.change'), 'a right from an override is never passed on');
  for (const id of ['bayo', 'boss']) assert.deepEqual(grantsFor(view, id), { roles: [], permissions: false, give: [], manage: false }, id);
});
