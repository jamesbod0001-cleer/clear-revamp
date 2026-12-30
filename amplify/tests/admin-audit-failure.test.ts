import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { Logger } from '@aws-lambda-powertools/logger';
import { FakeDb } from '../test-support/fake-backend';

// A staff action that leaves no audit row and raises no alarm is invisible. Anything that changes something is
// audited before it runs, and refused if that can't be written; any other audit write that fails is logged as
// ADMIN_AUDIT_WRITE_FAILED, which backend.ts turns into an alarm.
const db = new FakeDb();
const shared: any = db.client();
(globalThis as any).__fakeClient = shared;
(CognitoIdentityProviderClient.prototype as any).send = async (command: any) => {
  const name = command.constructor.name;
  if (name === 'ListUsersCommand') return { Users: [{ Username: `login-${/sub = "(.+)"/.exec(command.input.Filter)![1]}` }] };
  if (name === 'AdminGetUserCommand') return { UserMFASettingList: ['SOFTWARE_TOKEN_MFA'] };
  return {};
};
process.env.USER_POOL_ID = 'pool';
process.env.VAULT_BUCKET = 'vault';
process.env.AWS_REGION ??= 'eu-west-1';
process.env.AWS_ACCESS_KEY_ID ??= 'test';
process.env.AWS_SECRET_ACCESS_KEY ??= 'test';

const logged: { message: string; extra: any }[] = [];
(Logger.prototype as any).error = function (message: string, ...extra: any[]) { logged.push({ message, extra }); };
const auditFailures = () => logged.filter(l => l.message === 'ADMIN_AUDIT_WRITE_FAILED');

const { handler: adminAction } = await import('../functions/admin-action/handler');
const { handler: adminQuery } = await import('../functions/admin-query/handler');
const act = (action: string, role: string, payload: unknown = {}, sub = 'staff', reason: string | null = 'Checked with the customer') => (adminAction as any)({
  identity: { sub, groups: [role], claims: { jti: 'session' } }, arguments: { action, payload: JSON.stringify(payload), reason },
});
const query = (view: string, role: string, params: unknown = {}) => (adminQuery as any)({
  identity: { sub: 'staff', groups: [role] }, arguments: { view, params: JSON.stringify(params) },
});

/** Audit writes fail (as a returned error, or a thrown one) while `when` holds for the row. */
function failAudits(when: (row: any) => boolean, how: 'errors' | 'throw' = 'errors') {
  const models = shared.models;
  shared.models = new Proxy({}, { get: (_t, name: string) => name !== 'AdminAuditLog' ? models[name]
    : new Proxy(models[name], { get: (t: any, prop: string) => prop !== 'create' ? t[prop] : async (row: any) => {
      if (!when(row)) return t.create(row);
      if (how === 'throw') throw new Error('DynamoDB unavailable');
      return { data: null, errors: [{ message: 'write failed' }] };
    } }) });
  return () => { shared.models = models; };
}

beforeEach(() => {
  db.tables.clear();
  logged.length = 0;
  db.seed('StaffMember', { id: 'staff', name: 'Staff', status: 'ACTIVE', shift: '00:00–00:00' });
  db.seed('StaffMember', { id: 'boss', name: 'Boss', status: 'ACTIVE', shift: '00:00–00:00' });
  db.seed('StaffSecurityPolicy', { id: 'default', requireMoneyReauth: false, blockLinkedAccounts: false, alertOffShift: false });
});

test('a change that can’t be audited first is not made', async () => {
  db.seed('ScamReport', { id: 'r1' });
  for (const how of ['errors', 'throw'] as const) {
    const undo = failAudits(() => true, how);
    try { await assert.rejects(act('scamReport.remove', 'SUPPORT_AGENT', { id: 'r1' }), /AUDIT_FAILED/); } finally { undo(); }
    assert.equal(db.table('ScamReport').get('r1')!.removedAt, undefined, `not removed (${how})`);
  }
  assert.ok(auditFailures().length >= 2, 'each refused write is logged for the alarm');
});

test('every change, not only sensitive ones, leaves an audit row before it runs', async () => {
  db.seed('ScamReport', { id: 'r1' });
  const result = await act('scamReport.remove', 'SUPPORT_AGENT', { id: 'r1' });
  assert.equal(result.ok, true);
  const actions = db.rows('AdminAuditLog').map(r => r.action);
  assert.deepEqual(actions, ['attempt:scamReport.remove', 'scamReport.remove']);
});

test('when only the after-the-fact row fails, the change stands and the failure is logged for the alarm', async () => {
  db.seed('ScamReport', { id: 'r1' });
  const undo = failAudits(row => row.action === 'scamReport.remove');
  try { assert.equal((await act('scamReport.remove', 'SUPPORT_AGENT', { id: 'r1' })).ok, true); } finally { undo(); }
  assert.ok(db.table('ScamReport').get('r1')!.removedAt, 'the change was made');
  assert.equal(db.rows('AdminAuditLog')[0].action, 'attempt:scamReport.remove', 'the attempt row still records it');
  assert.equal(auditFailures().length, 1);
  assert.equal(auditFailures()[0].extra[0].action, 'scamReport.remove');
});

test('a refused attempt whose audit row fails is logged, not dropped', async () => {
  const undo = failAudits(row => String(row.action).startsWith('denied:'), 'throw');
  try { await assert.rejects(act('payout.retry', 'SUPPORT_AGENT', { agreementId: 'a' }), /FORBIDDEN/); } finally { undo(); }
  assert.equal(auditFailures().length, 1);
});

test('a request for a second admin whose audit row fails is logged, not dropped', async () => {
  db.seed('User', { id: 'customer', accountStatus: 'FROZEN' });
  const undo = failAudits(row => String(row.action).startsWith('approval.request:'));
  try {
    const asked = await act('user.unfreeze', 'SUPER_ADMIN', { userId: 'customer' });
    assert.ok(asked.pendingApprovalId);
  } finally { undo(); }
  assert.equal(auditFailures().length, 1);
});

test('a stored file is not handed out if viewing it can’t be audited', async () => {
  const undo = failAudits(row => row.action === 'file.view');
  try { await assert.rejects(query('fileUrl', 'SUPER_ADMIN', { key: 'disputes/d1/photo.jpg' }), /AUDIT_FAILED/); } finally { undo(); }
  assert.equal(auditFailures().length, 1);
  const ok = JSON.parse(await query('fileUrl', 'SUPER_ADMIN', { key: 'disputes/d1/photo.jpg' }));
  assert.match(ok.url, /disputes\/d1\/photo\.jpg/);
  assert.equal(db.rows('AdminAuditLog').at(-1)!.action, 'file.view');
});

test('a failed staff audit write raises an alarm from every staff function that writes one', () => {
  const backend = readFileSync(new URL('../backend.ts', import.meta.url), 'utf8');
  for (const fn of ['adminAction', 'adminQuery']) {
    assert.match(backend, new RegExp(`\\['ADMIN_AUDIT_WRITE_FAILED[A-Z_]*', backend\\.${fn}\\]`), fn);
  }
});
