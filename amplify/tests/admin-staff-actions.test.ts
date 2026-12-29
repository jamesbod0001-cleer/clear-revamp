import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { LambdaClient, InvokeCommand } from '@aws-sdk/client-lambda';
import { FakeDb } from '../test-support/fake-backend';
import { failedPayoutCount, payoutWaiting } from '../functions/shared/payout-hold';
import { redactAdmin } from '../functions/shared/admin-redaction';
import { describeAccess } from '../functions/shared/customer-support';

const db = new FakeDb();

/** A filtered list() is a table scan: each call reads the next few rows and only then applies the filter. */
function scanPagedClient(pageSize: number) {
  const base = db.client();
  return { ...base, models: new Proxy({}, { get: (_t, name: string) => {
    const model = db.model(name);
    return new Proxy(model, { get: (target: any, prop: string) => prop !== 'list' ? target[prop] : async (args: any = {}) => {
      const rows = db.rows(name), start = Number(args.nextToken ?? 0);
      const matching: any[] = (await target.list({ filter: args.filter })).data;
      return { data: rows.slice(start, start + pageSize).filter(r => matching.includes(r)), nextToken: start + pageSize < rows.length ? String(start + pageSize) : null };
    } });
  } }) };
}
const client = scanPagedClient(2);
(globalThis as any).__fakeClient = client;

// Cognito: staff have an authenticator app; customer logins exist unless listed as missing.
const cognitoCalls: { name: string; input: any }[] = [];
const missingLogins = new Set<string>();
(CognitoIdentityProviderClient.prototype as any).send = async (command: any) => {
  const name = command.constructor.name, input = command.input;
  cognitoCalls.push({ name, input });
  if (name === 'ListUsersCommand') {
    const sub = /sub = "(.+)"/.exec(input.Filter)![1];
    return { Users: missingLogins.has(sub) ? [] : [{ Username: `login-${sub}` }] };
  }
  if (name === 'AdminGetUserCommand') return { UserMFASettingList: ['SOFTWARE_TOKEN_MFA'] };
  return {};
};
process.env.USER_POOL_ID = 'pool';

const { handler } = await import('../functions/admin-action/handler');
const act = async (action: string, role: string, payload: unknown = {}, sub = 'staff') => (handler as any)({
  identity: { sub, groups: [role], claims: { jti: 'session' } }, arguments: { action, payload: JSON.stringify(payload), reason: 'Checked with the customer' },
});
/** Runs a four-eyes action the way staff do: ask, a second admin approves, the requester carries it out. */
async function actWithApproval(action: string, role: string, payload: unknown) {
  const asked = await act(action, role, payload);
  assert.equal(asked.ok, false);
  assert.ok(asked.pendingApprovalId);
  await act('approval.decide', 'SUPER_ADMIN', { id: asked.pendingApprovalId, approve: true }, 'boss');
  return act('approval.execute', role, { id: asked.pendingApprovalId });
}

beforeEach(() => {
  db.tables.clear();
  cognitoCalls.length = 0;
  missingLogins.clear();
  db.seed('StaffMember', { id: 'staff', name: 'Staff', status: 'ACTIVE', shift: '00:00–00:00' });
  db.seed('StaffMember', { id: 'boss', name: 'Boss', status: 'ACTIVE', shift: '00:00–00:00' });
  db.seed('StaffSecurityPolicy', { id: 'default', requireMoneyReauth: false, blockLinkedAccounts: false, alertOffShift: false });
});

const failedPayouts = (agreementId: string, n: number, extra: Record<string, unknown> = {}) => {
  for (let i = 0; i < n; i++) db.seed('Payout', { id: `${agreementId}-f${i}`, agreementId, status: 'FAILED', ...extra });
};
const otherPayouts = (n: number) => { for (let i = 0; i < n; i++) db.seed('Payout', { id: `other-${i}`, agreementId: 'someone-else', status: 'SUCCESSFUL' }); };

test('retry counts every failed payout on the deal, however far into the table they sit', async () => {
  otherPayouts(7);
  failedPayouts('a', 3);
  db.seed('Agreement', { id: 'a', status: 'PROCESSING_RELEASE', payoutHold: true, payoutHoldReason: 'PAYOUT_FAILED' });
  assert.equal(await failedPayoutCount(client, 'a'), 3);
  const result = await act('payout.retry', 'FINANCE_OPS', { agreementId: 'a' });
  assert.equal(result.ok, true);
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.payoutHold, false);
  assert.equal(a.payoutHoldReason, null);
  // The sweeper holds again when failed minus this number reaches 3, so it must equal the failures so far.
  assert.equal(a.payoutAttemptsBase, 3);
});

test('a held milestone payout can be retried while the deal itself is still in progress', async () => {
  db.seed('Agreement', { id: 'a', status: 'IN_PROGRESS', payoutHold: true, payoutHoldReason: 'PAYOUT_FAILED' });
  db.seed('Milestone', { id: 'm1', agreementId: 'a', status: 'PROCESSING_RELEASE' });
  failedPayouts('a', 3, { milestoneId: 'm1' });
  assert.equal(await payoutWaiting(client, db.table('Agreement').get('a') as any), true);
  await act('payout.retry', 'FINANCE_OPS', { agreementId: 'a' });
  assert.equal(db.table('Agreement').get('a')!.payoutHold, false);
  assert.equal(db.table('Agreement').get('a')!.payoutAttemptsBase, 3);
});

test('retry is refused when no payout is waiting: no milestone is being released', async () => {
  db.seed('Agreement', { id: 'a', status: 'IN_PROGRESS', payoutHold: true, payoutHoldReason: 'LEDGER_MISMATCH' });
  db.seed('Milestone', { id: 'm1', agreementId: 'a', status: 'IN_PROGRESS' });
  db.seed('Milestone', { id: 'm2', agreementId: 'another', status: 'PROCESSING_RELEASE' });
  await assert.rejects(act('payout.retry', 'FINANCE_OPS', { agreementId: 'a' }), /NOT_PROCESSING\|This agreement is not waiting for a payout\./);
  assert.equal(db.table('Agreement').get('a')!.payoutHold, true);
  db.seed('Agreement', { id: 'done', status: 'RELEASED', payoutHold: true });
  await assert.rejects(act('payout.retry', 'FINANCE_OPS', { agreementId: 'done' }), /NOT_PROCESSING/);
});

test('accepting a bank name frees a held milestone payout and resets the attempt count', async () => {
  db.seed('Agreement', { id: 'a', status: 'FUNDED', payoutHold: true, payoutHoldReason: 'NAME_MISMATCH', recipientId: 'seller', recipientAccountNumber: '0123456789', recipientBankCode: '058' });
  db.seed('Milestone', { id: 'm1', agreementId: 'a', status: 'PROCESSING_RELEASE' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', userId: 'seller', bankResolvedName: 'ADE STORES' });
  otherPayouts(5);
  failedPayouts('a', 2, { milestoneId: 'm1' });
  const done = await actWithApproval('payout.acceptName', 'SUPER_ADMIN', { agreementId: 'a', bankName: 'ADE STORES' });
  assert.equal(done.ok, true);
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.payoutHold, false);
  assert.equal(a.payoutAttemptsBase, 2);
  assert.equal(db.table('PayoutDestination').get('0123456789058')!.nameAcceptedName, 'ADE STORES');
});

test('ending a new bank account’s wait needs a second admin, frees only that wait, and never lifts an account lock', async () => {
  const soon = new Date(Date.now() + 50 * 60_000).toISOString();
  db.seed('Agreement', { id: 'a', status: 'PROCESSING_RELEASE', recipientId: 'seller', recipientAccountNumber: '0123456789', recipientBankCode: '058' });
  db.seed('User', { id: 'seller', firstPayoutHoldUntil: soon });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', userId: 'seller', createdAt: new Date(Date.now() - 10 * 60_000).toISOString() });
  const { releaseStore, holdReleased } = await import('../functions/shared/new-bank-hold');
  const items = new Map<string, any>();
  releaseStore.current = { send: async (command: any) => command.input.Item ? (items.set(command.input.Item.id, command.input.Item), {}) : { Item: items.get(command.input.Key.id) } };
  process.env.ACCOUNT_SECURITY_TABLE = 'security';
  // One admin alone only files a request: nothing changes yet.
  const asked = await act('payout.releaseNewBankHold', 'SUPER_ADMIN', { agreementId: 'a' });
  assert.ok(asked.pendingApprovalId);
  assert.equal(db.table('User').get('seller')!.firstPayoutHoldUntil, soon);
  assert.equal(items.size, 0);
  const done = await actWithApproval('payout.releaseNewBankHold', 'SUPER_ADMIN', { agreementId: 'a' });
  assert.equal(done.ok, true);
  assert.ok(Date.parse(db.table('User').get('seller')!.firstPayoutHoldUntil) <= Date.now());
  assert.equal(await holdReleased('seller', { accountNumber: '0123456789', bankCode: '058' }), true);
  assert.equal([...items.values()][0].releasedBy, 'staff');
  // Already released: nothing left to end.
  await assert.rejects(actWithApproval('payout.releaseNewBankHold', 'SUPER_ADMIN', { agreementId: 'a' }), /NOT_WAITING/);
  // A 30-day account lock is not a new-bank wait.
  db.seed('Agreement', { id: 'b', status: 'PROCESSING_RELEASE', recipientId: 'locked', recipientAccountNumber: '1111111111', recipientBankCode: '058' });
  const lockedUntil = new Date(Date.now() + 30 * 86_400_000).toISOString();
  db.seed('User', { id: 'locked', firstPayoutHoldUntil: lockedUntil });
  db.seed('PayoutDestination', { accountNumber: '1111111111', bankCode: '058', userId: 'locked', createdAt: new Date().toISOString() });
  await assert.rejects(actWithApproval('payout.releaseNewBankHold', 'SUPER_ADMIN', { agreementId: 'b' }), /ACCOUNT_LOCKED/);
  assert.equal(db.table('User').get('locked')!.firstPayoutHoldUntil, lockedUntil);
  // A deal held for another reason, or not paying out, is refused.
  db.seed('Agreement', { id: 'c', status: 'PROCESSING_RELEASE', payoutHold: true, payoutHoldReason: 'NAME_MISMATCH', recipientId: 'seller', recipientAccountNumber: '0123456789', recipientBankCode: '058' });
  await assert.rejects(actWithApproval('payout.releaseNewBankHold', 'SUPER_ADMIN', { agreementId: 'c' }), /NOT_WAITING/);
  // Support agents cannot ask at all.
  await assert.rejects(act('payout.releaseNewBankHold', 'SUPPORT_AGENT', { agreementId: 'a' }), /FORBIDDEN/);
});

test('changing the payout account works from bank and last four digits, and gives the new account three attempts', async () => {
  db.seed('Agreement', { id: 'a', status: 'PROCESSING_RELEASE', payoutHold: true, payoutHoldReason: 'PAYOUT_FAILED', recipientId: 'seller', recipientAccountNumber: '0123456789', recipientBankCode: '058' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', userId: 'seller' });
  db.seed('PayoutDestination', { accountNumber: '2222229999', bankCode: '044', userId: 'someone-else' });
  db.seed('PayoutDestination', { accountNumber: '1111119999', bankCode: '044', userId: 'seller' });
  otherPayouts(5);
  failedPayouts('a', 3);
  await act('payout.changeDestination', 'FINANCE_OPS', { agreementId: 'a', bankCode: '044', last4: '9999' });
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.recipientAccountNumber, '1111119999');
  assert.equal(a.recipientBankCode, '044');
  assert.equal(a.payoutHold, false);
  assert.equal(a.payoutAttemptsBase, 3);
});

test('a payout account that is not one of the seller’s own is refused and nothing changes', async () => {
  db.seed('Agreement', { id: 'a', status: 'PROCESSING_RELEASE', payoutHold: true, recipientId: 'seller', recipientAccountNumber: '0123456789', recipientBankCode: '058' });
  db.seed('PayoutDestination', { accountNumber: '2222229999', bankCode: '044', userId: 'someone-else' });
  db.seed('PayoutDestination', { accountNumber: '3333338888', bankCode: '033', userId: 'seller' });
  db.seed('PayoutDestination', { accountNumber: '4444448888', bankCode: '033', userId: 'seller' });
  await assert.rejects(act('payout.changeDestination', 'FINANCE_OPS', { agreementId: 'a', bankCode: '044', last4: '9999' }), /INVALID_DESTINATION/);
  await assert.rejects(act('payout.changeDestination', 'FINANCE_OPS', { agreementId: 'a', accountNumber: '2222229999', bankCode: '044' }), /INVALID_DESTINATION/);
  // Two saved accounts with the same bank and ending: staff must not guess which one is paid.
  await assert.rejects(act('payout.changeDestination', 'FINANCE_OPS', { agreementId: 'a', bankCode: '033', last4: '8888' }), /INVALID_DESTINATION/);
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.recipientAccountNumber, '0123456789');
  assert.equal(a.payoutHold, true);
});

test('expired suspensions end for every suspended customer, and one missing login does not stop the rest', async () => {
  const past = new Date(Date.now() - 3_600_000).toISOString(), future = new Date(Date.now() + 86_400_000).toISOString();
  for (let i = 0; i < 5; i++) db.seed('User', { id: `active-${i}`, accountStatus: 'ACTIVE' });
  db.seed('User', { id: 'gone', accountStatus: 'SUSPENDED', suspendedUntil: past });
  db.seed('User', { id: 'due', accountStatus: 'SUSPENDED', suspendedUntil: past, suspendCategory: 'Other', suspendReason: 'A reason given' });
  db.seed('User', { id: 'later', accountStatus: 'SUSPENDED', suspendedUntil: future });
  missingLogins.add('gone');
  const out = JSON.parse(await (handler as any)({ mode: 'expireSuspensions' }));
  assert.deepEqual(out, { restored: 1, failed: 1 });
  const due = db.table('User').get('due')!;
  assert.equal(due.accountStatus, 'ACTIVE');
  assert.equal(due.suspendedUntil, null);
  assert.equal(db.table('User').get('later')!.accountStatus, 'SUSPENDED');
  assert.equal(db.table('User').get('gone')!.accountStatus, 'SUSPENDED');
  assert.ok(cognitoCalls.some(c => c.name === 'AdminEnableUserCommand' && c.input.Username === 'login-due'));
});

test('staff can end a suspension early; it needs a second admin and clears the suspension details', async () => {
  db.seed('User', { id: 'cust', accountStatus: 'SUSPENDED', suspendedUntil: new Date(Date.now() + 86_400_000).toISOString(), suspendCategory: 'Other', suspendReason: 'A reason given' });
  const done = await actWithApproval('user.unfreeze', 'SUPERVISOR', { userId: 'cust' });
  assert.match(done.message, /Suspension ended/);
  const u = db.table('User').get('cust')!;
  assert.equal(u.accountStatus, 'ACTIVE');
  assert.equal(u.suspendedUntil, null);
  assert.equal(u.suspendReason, null);
  assert.ok(cognitoCalls.some(c => c.name === 'AdminEnableUserCommand'));
  assert.equal(describeAccess({ Enabled: false }, { accountStatus: 'SUSPENDED' }).problems[0].fix, 'user.unfreeze');
  assert.equal(describeAccess({ Enabled: false }, { accountStatus: 'CLOSED' }).problems[0].fix, undefined);
});

test('a check that was already decided cannot be rejected or approved again', async () => {
  db.seed('IdentityVerification', { id: 'v', userId: 'cust', status: 'VERIFIED' });
  db.seed('BusinessVerification', { id: 'b', userId: 'cust', status: 'APPROVED', registeredName: 'Ade Stores', registryStatus: 'ACTIVE' });
  db.seed('BusinessVerification', { id: 'r', userId: 'cust', status: 'REJECTED', registeredName: 'Ade Stores', registryStatus: 'ACTIVE' });
  await assert.rejects(act('kyc.reject', 'RISK_ANALYST', { id: 'v' }), /NOT_IN_REVIEW\|This ID check is no longer waiting for review/);
  await assert.rejects(act('kyb.reject', 'RISK_ANALYST', { id: 'b' }), /NOT_IN_REVIEW\|This business check is no longer waiting for review/);
  await assert.rejects(act('kyb.approve', 'RISK_ANALYST', { id: 'r' }), /NOT_IN_REVIEW/);
  assert.equal(db.table('IdentityVerification').get('v')!.status, 'VERIFIED');
  assert.equal(db.table('BusinessVerification').get('b')!.status, 'APPROVED');
  assert.equal(db.rows('Activity').length, 0);
});

test('a business check that is waiting can still be rejected', async () => {
  db.seed('BusinessVerification', { id: 'b', userId: 'cust', status: 'SUBMITTED' });
  await act('kyb.reject', 'RISK_ANALYST', { id: 'b' });
  assert.equal(db.table('BusinessVerification').get('b')!.status, 'REJECTED');
});

test('removing a business verification returns the account to ID level and takes the badge off', async () => {
  db.seed('User', { id: 'cust', kycTier: 'BUSINESS', businessName: 'Ade Stores', ninVerifiedAt: '2026-01-01T00:00:00.000Z' });
  db.seed('BusinessVerification', { id: 'b', userId: 'cust', status: 'APPROVED' });
  db.seed('Storefront', { id: 's', ownerId: 'cust', isRegisteredBusiness: true });
  const asked = await act('kyb.revoke', 'RISK_ANALYST', { userId: 'cust' });
  assert.equal(asked.ok, false, 'needs a second admin');
  assert.equal(db.table('User').get('cust')!.kycTier, 'BUSINESS');
  await act('approval.decide', 'SUPER_ADMIN', { id: asked.pendingApprovalId, approve: true }, 'boss');
  await act('approval.execute', 'RISK_ANALYST', { id: asked.pendingApprovalId });
  const u = db.table('User').get('cust')!;
  assert.equal(u.kycTier, 'NIN');
  assert.equal(u.businessName, null);
  assert.equal(db.table('BusinessVerification').get('b')!.status, 'REJECTED');
  assert.equal(db.table('Storefront').get('s')!.isRegisteredBusiness, false);
  await assert.rejects(act('kyb.revoke', 'RISK_ANALYST', { userId: 'cust' }).then(async r => act('approval.decide', 'SUPER_ADMIN', { id: r.pendingApprovalId, approve: true }, 'boss').then(() => act('approval.execute', 'RISK_ANALYST', { id: r.pendingApprovalId }))), /NOT_BUSINESS/);
});

test('an extra permission can be given, taken away and returned to the role', async () => {
  db.seed('StaffMember', { id: 'agent', name: 'Agent', status: 'ACTIVE', role: 'SUPPORT_AGENT', permissionOverrides: JSON.stringify({ 'refund.issue': true, 'kyc.review': false }) });
  await actWithApproval('staff.permission.override', 'SUPER_ADMIN', { staffId: 'agent', permission: 'refund.issue', value: null });
  assert.deepEqual(JSON.parse(db.table('StaffMember').get('agent')!.permissionOverrides), { 'kyc.review': false });
  await actWithApproval('staff.permission.override', 'SUPER_ADMIN', { staffId: 'agent', permission: 'kyc.review', value: true });
  assert.deepEqual(JSON.parse(db.table('StaffMember').get('agent')!.permissionOverrides), { 'kyc.review': true });
  await assert.rejects(actWithApproval('staff.permission.override', 'SUPER_ADMIN', { staffId: 'agent', permission: 'made.up', value: true }), /INVALID/);
});

test('expired or already-decided approvals are refused in plain words', async () => {
  const past = new Date(Date.now() - 1000).toISOString();
  db.seed('ApprovalRequest', { id: 'old', requestedById: 'staff', action: 'user.unfreeze', payload: '{"userId":"cust"}', status: 'PENDING', expiresAt: past });
  db.seed('ApprovalRequest', { id: 'stale', requestedById: 'staff', action: 'user.unfreeze', payload: '{"userId":"cust"}', status: 'APPROVED', expiresAt: past });
  db.seed('ApprovalRequest', { id: 'decided', requestedById: 'staff', action: 'user.unfreeze', payload: '{"userId":"cust"}', status: 'REJECTED', expiresAt: new Date(Date.now() + 60_000).toISOString() });
  await assert.rejects(act('approval.decide', 'SUPER_ADMIN', { id: 'old', approve: true }, 'boss'), /NOT_PENDING\|This request has expired\./);
  await assert.rejects(act('approval.decide', 'SUPER_ADMIN', { id: 'decided', approve: true }, 'boss'), /NOT_PENDING\|This request has already been decided\./);
  await assert.rejects(act('approval.execute', 'SUPERVISOR', { id: 'stale' }), /NOT_APPROVED\|This approval has expired\./);
  await assert.rejects(act('approval.execute', 'SUPERVISOR', { id: 'decided' }), /NOT_APPROVED\|This request is not approved/);
});

test('a decided cancellation review closes its case even when the case sits deep in the table', async () => {
  for (let i = 0; i < 6; i++) db.seed('ExceptionCase', { id: `x${i}`, kind: 'OTHER', status: 'OPEN' });
  db.seed('ExceptionCase', { id: 'review', kind: 'CANCEL_REVIEW', status: 'OPEN', agreementId: 'a' });
  db.seed('Agreement', { id: 'a', amount: 0, status: 'FUNDED', cancelRequestStatus: 'REVIEW', senderId: 'buyer', recipientId: 'seller' });
  await act('cancel.reject', 'SUPER_ADMIN', { agreementId: 'a' });
  assert.equal(db.table('Agreement').get('a')!.cancelRequestStatus, 'REVIEW_REJECTED');
  assert.equal(db.table('ExceptionCase').get('review')!.status, 'RESOLVED');
});

test('a data export covers disputes and chats on every deal the customer is part of', async () => {
  const { S3Client } = await import('@aws-sdk/client-s3');
  const stored: any[] = [];
  (S3Client.prototype as any).send = async (command: any) => { stored.push(command.input); return {}; };
  process.env.VAULT_BUCKET = 'vault';
  process.env.AWS_REGION ??= 'eu-west-1';
  process.env.AWS_ACCESS_KEY_ID ??= 'test';
  process.env.AWS_SECRET_ACCESS_KEY ??= 'test';
  db.seed('User', { id: 'cust', firstName: 'Ada' });
  db.seed('DataExportRequest', { id: 'req', userId: 'cust', status: 'REQUESTED', email: 'ada@example.com', requestedAt: '2026-12-01T00:00:00.000Z' });
  db.seed('Agreement', { id: 'a', senderId: 'cust', recipientId: 'seller' });
  db.seed('Dispute', { id: 'd-other', agreementId: 'a', raisedById: 'seller' });
  db.seed('Dispute', { id: 'd-unrelated', agreementId: 'zzz', raisedById: 'seller' });
  db.seed('AgreementMessage', { id: 'm1', agreementId: 'a', senderId: 'seller', body: 'On its way' });
  db.seed('AgreementMessage', { id: 'm2', agreementId: 'zzz', senderId: 'seller', body: 'Not theirs' });
  const done = await actWithApproval('dataExport.fulfil', 'SUPER_ADMIN', { userId: 'cust' });
  assert.equal(done.ok, true);
  const file = JSON.parse(stored.find(s => s.Body).Body);
  assert.deepEqual(file.disputes.map((d: any) => d.id), ['d-other']);
  assert.deepEqual(file.chats.map((m: any) => m.id), ['m1']);
  assert.equal(db.table('DataExportRequest').get('req')!.status, 'SENT');
  const data = JSON.parse(done.data);
  assert.equal(data.email, 'ada@example.com');
  assert.match(data.url, /^https:\/\//);
  db.seed('User', { id: 'nobody' });
  await assert.rejects(actWithApproval('dataExport.fulfil', 'SUPER_ADMIN', { userId: 'nobody' }), /NO_EXPORT_REQUEST\|This customer has no data request waiting\./);
});

test('finance staff can get a new link while the data request case is open, close the case, and not after', async () => {
  process.env.VAULT_BUCKET = 'vault';
  process.env.AWS_REGION ??= 'eu-west-1';
  process.env.AWS_ACCESS_KEY_ID ??= 'test';
  process.env.AWS_SECRET_ACCESS_KEY ??= 'test';
  const { S3Client } = await import('@aws-sdk/client-s3');
  let files = 0;
  (S3Client.prototype as any).send = async (command: any) => { if (command.input.Body) files++; return {}; };
  db.seed('User', { id: 'cust', firstName: 'Ada' });
  db.seed('DataExportRequest', { id: 'req', userId: 'cust', status: 'REQUESTED', email: 'ada@example.com', requestedAt: '2026-12-01T00:00:00.000Z' });
  for (let i = 0; i < 5; i++) db.seed('ExceptionCase', { id: `other-${i}`, kind: 'PAYOUT_FAILED', status: 'OPEN', userId: 'cust' });
  db.seed('ExceptionCase', { id: 'case', kind: 'DATA_EXPORT', status: 'OPEN', userId: 'cust' });
  // The case cannot be closed before anything was prepared.
  await assert.rejects(act('dataExport.close', 'FINANCE_OPS', { id: 'case', resolution: 'Sent' }), /Prepare the export and send the link before you close this case\./);
  assert.equal((await actWithApproval('dataExport.fulfil', 'FINANCE_OPS', { userId: 'cust' })).ok, true);
  // The link was lost or stopped working: the same request gives a fresh file and link.
  const again = await actWithApproval('dataExport.fulfil', 'FINANCE_OPS', { userId: 'cust' });
  assert.match(JSON.parse(again.data).url, /^https:\/\//);
  assert.match(again.message, /can stop working within hours/);
  assert.equal(files, 2);
  // Finance Ops has no risk.manage, and closes only data request cases, with a note.
  await assert.rejects(act('exception.update', 'FINANCE_OPS', { id: 'case', status: 'RESOLVED', resolution: 'Sent' }));
  await assert.rejects(act('dataExport.close', 'FINANCE_OPS', { id: 'other-0', resolution: 'Sent' }), /This is not a data request case\./);
  await assert.rejects(act('dataExport.close', 'FINANCE_OPS', { id: 'case', resolution: ' ' }), /Say what you did/);
  await assert.rejects(act('dataExport.close', 'SUPPORT_AGENT', { id: 'case', resolution: 'Sent' }));
  assert.equal((await act('dataExport.close', 'FINANCE_OPS', { id: 'case', resolution: 'Link emailed on 2 December' })).ok, true);
  assert.equal(db.table('ExceptionCase').get('case')!.status, 'RESOLVED');
  assert.equal(db.table('ExceptionCase').get('case')!.resolution, 'Link emailed on 2 December');
  assert.equal(db.table('ExceptionCase').get('other-0')!.status, 'OPEN');
  // With the case closed, the old request cannot be used to export again.
  await assert.rejects(actWithApproval('dataExport.fulfil', 'FINANCE_OPS', { userId: 'cust' }), /already been prepared and its case is closed/);
  assert.equal(files, 2);
});

test('yes/no flags about a phone reach the console; phone numbers stay masked', () => {
  const out = redactAdmin({ access: { phoneVerified: true, emailVerified: false }, phoneNumber: '+2348035551234', phone: 2348035551234 }, false);
  assert.equal(out.access.phoneVerified, true);
  assert.equal(out.access.emailVerified, false);
  assert.equal(out.phoneNumber, '••••1234');
  assert.equal(out.phone, undefined);
});

test('support can correct a typed name alone; the change is cleaned up and written to the audit log', async () => {
  db.seed('User', { id: 'cust', firstName: 'Adeolla', lastName: 'Adegbaju', kycTier: 'PHONE' });
  const done = await act('user.changeName', 'SUPPORT_AGENT', { userId: 'cust', firstName: '  adeola ', lastName: 'ADEGBAJU' });
  assert.equal(done.ok, true);
  const saved = db.table('User').get('cust')!;
  assert.deepEqual([saved.firstName, saved.lastName, saved.legalFirstName ?? null], ['Adeola', 'Adegbaju', null]);
  const log = db.rows('AdminAuditLog').find(r => r.action === 'user.changeName')!;
  assert.equal(log.targetId, 'cust');
  assert.match(log.before, /Adeolla/);
  assert.match(log.after, /Adeola/);
  await assert.rejects(act('user.changeName', 'SUPPORT_AGENT', { userId: 'cust', firstName: 'Adeola', lastName: 'Adegbaju' }), /NO_CHANGE/);
  await assert.rejects(act('user.changeName', 'SUPPORT_AGENT', { userId: 'cust', firstName: 'A', lastName: 'Adegbaju' }), /INVALID/);
  await assert.rejects(act('user.changeName', 'SUPPORT_AGENT', { userId: 'cust', firstName: 'Adeola1', lastName: 'Adegbaju' }), /INVALID/);
  await assert.rejects(act('user.changeName', 'FINANCE_OPS', { userId: 'cust', firstName: 'Ade', lastName: 'Ola' }), /FORBIDDEN/);
  await assert.rejects(act('user.changeName', 'SUPPORT_AGENT', { userId: 'staff', firstName: 'Ade', lastName: 'Ola' }), /FORBIDDEN/);
});

test('a name that came from an ID check changes only after a second admin approves, and the ID name changes with it', async () => {
  db.seed('User', { id: 'cust', firstName: 'John', lastName: 'Doe', legalFirstName: 'John', legalLastName: 'Doe', kycTier: 'NIN', nameLocked: true });
  const payload = { userId: 'cust', firstName: 'Adeola', lastName: "O'Brien-Adegbaju" };
  const asked = await act('user.changeName', 'SUPPORT_AGENT', payload);
  assert.equal(asked.ok, false);
  assert.equal(db.table('User').get('cust')!.firstName, 'John');
  const done = await actWithApproval('user.changeName', 'SUPPORT_AGENT', payload);
  assert.equal(done.ok, true);
  const saved = db.table('User').get('cust')!;
  assert.deepEqual([saved.firstName, saved.lastName, saved.legalFirstName, saved.legalLastName, saved.nameLocked, saved.kycTier], ['Adeola', "O'Brien-Adegbaju", 'Adeola', "O'Brien-Adegbaju", true, 'NIN']);
});

// ---- No debts (owner, 8 Dec 2026): old seller debts are written off by staff, never taken from a payout.

const oldDebt = (extra: Record<string, unknown> = {}) => db.seed('FeeRecovery', { id: 'FEE-old-deal', sellerId: 'seller', sellerIds: ['seller'], agreementId: 'old-deal', amount: 400, reason: 'SELLER_CANCEL', status: 'OPEN', ...extra });

test('writing off an old seller debt needs a reason and a second admin, then marks it waived with who did it and an audit record', async () => {
  oldDebt();
  const noReason = (reason: unknown) => (handler as any)({ identity: { sub: 'staff', groups: ['SUPER_ADMIN'], claims: { jti: 'session' } }, arguments: { action: 'debt.writeOff', payload: JSON.stringify({ id: 'FEE-old-deal' }), reason } });
  for (const reason of [undefined, '', '   ']) await assert.rejects(noReason(reason), /REASON_REQUIRED/);
  assert.equal(db.rows('ApprovalRequest').length, 0);
  await assert.rejects(act('debt.writeOff', 'SUPPORT_AGENT', { id: 'FEE-old-deal' }), /FORBIDDEN/);

  // Asked alone, even by a super admin, nothing changes: it waits for a second admin.
  const asked = await act('debt.writeOff', 'SUPER_ADMIN', { id: 'FEE-old-deal' });
  assert.deepEqual([asked.ok, asked.message], [false, 'Requires a second admin. Sent for approval.']);
  const request = db.table('ApprovalRequest').get(asked.pendingApprovalId)!;
  assert.deepEqual([request.action, request.status, request.requestedById, JSON.parse(request.payload)], ['debt.writeOff', 'PENDING', 'staff', { id: 'FEE-old-deal' }]);
  assert.deepEqual([db.table('FeeRecovery').get('FEE-old-deal')!.status, db.table('FeeRecovery').get('FEE-old-deal')!.waivedById], ['OPEN', undefined]);
  assert.equal(db.rows('AdminAuditLog').filter(r => r.action === 'debt.writeOff').length, 0);
  // The requester cannot carry it out before it is approved.
  await assert.rejects(act('approval.execute', 'SUPER_ADMIN', { id: asked.pendingApprovalId }), /NOT_APPROVED/);
  assert.equal(db.table('FeeRecovery').get('FEE-old-deal')!.status, 'OPEN');

  await act('approval.decide', 'SUPER_ADMIN', { id: asked.pendingApprovalId, approve: true }, 'boss');
  const done = await act('approval.execute', 'SUPER_ADMIN', { id: asked.pendingApprovalId });
  assert.deepEqual([done.ok, done.message], [true, 'Debt written off.']);
  const row = db.table('FeeRecovery').get('FEE-old-deal')!;
  assert.deepEqual([row.status, row.waivedById, row.amount, row.recoveredOnPayoutId], ['WAIVED', 'staff', 400, undefined]);
  const logs = db.rows('AdminAuditLog').filter(r => r.action === 'debt.writeOff');
  assert.equal(logs.length, 1);
  const [log] = logs;
  assert.deepEqual([log.actorId, log.targetType, log.targetId, log.sensitive, log.reason], ['staff', 'FeeRecovery', 'FEE-old-deal', true, 'Checked with the customer']);
  assert.deepEqual(JSON.parse(log.before), { status: 'OPEN', amount: 400, sellerId: 'seller', agreementId: 'old-deal', reason: 'SELLER_CANCEL' });
  assert.deepEqual(JSON.parse(log.after), { status: 'WAIVED' });
  // The approval is used up: the same request cannot write anything off again.
  await assert.rejects(act('approval.execute', 'SUPER_ADMIN', { id: asked.pendingApprovalId }), /NOT_APPROVED/);
});

test('only an open debt can be written off: one already taken from a payout, or already waived, stays as it is', async () => {
  for (const before of [{ status: 'RECOVERED', recoveredOnAgreementId: 'later-deal', recoveredOnPayoutId: 'AGREEMENT:later-deal' }, { status: 'WAIVED', waivedById: 'boss' }]) {
    db.tables.get('ApprovalRequest')?.clear();
    oldDebt(before);
    await assert.rejects(actWithApproval('debt.writeOff', 'SUPER_ADMIN', { id: 'FEE-old-deal' }), /NOT_OPEN\|This debt is no longer open\./, before.status);
    const row = db.table('FeeRecovery').get('FEE-old-deal')!;
    assert.deepEqual([row.status, row.waivedById, row.recoveredOnPayoutId], [before.status, (before as any).waivedById, (before as any).recoveredOnPayoutId]);
  }
  await assert.rejects(actWithApproval('debt.writeOff', 'SUPER_ADMIN', { id: 'no-such-debt' }), /NOT_FOUND/);
  assert.equal(db.rows('AdminAuditLog').filter(r => r.action === 'debt.writeOff').length, 0);
});

test('a debt that stops being open between the check and the write is not written off', async () => {
  oldDebt();
  const asked = await act('debt.writeOff', 'SUPER_ADMIN', { id: 'FEE-old-deal' });
  await act('approval.decide', 'SUPER_ADMIN', { id: asked.pendingApprovalId, approve: true }, 'boss');
  // The row reads as open, but the conditional write finds it already changed.
  const realGraphql = (client as any).graphql;
  (client as any).graphql = async (args: any) => {
    if (/WriteOffDebt/.test(args.query)) db.seed('FeeRecovery', { ...db.table('FeeRecovery').get('FEE-old-deal')!, status: 'RECOVERED', recoveredOnPayoutId: 'AGREEMENT:later-deal' });
    return realGraphql(args);
  };
  try { await assert.rejects(act('approval.execute', 'SUPER_ADMIN', { id: asked.pendingApprovalId }), /CHANGED\|This debt just changed\. Refresh and try again\./); }
  finally { (client as any).graphql = realGraphql; }
  const row = db.table('FeeRecovery').get('FEE-old-deal')!;
  assert.deepEqual([row.status, row.waivedById], ['RECOVERED', undefined]);
});

test('the retired fee waiver points staff to the write-off and changes nothing', async () => {
  oldDebt();
  db.seed('StaffMember', { ...db.table('StaffMember').get('staff')!, refundLimit: 1_000_000 });
  await assert.rejects(act('fee.waive', 'FINANCE_OPS', { id: 'FEE-old-deal' }), /NOT_ALLOWED\|Use “Write off” on the old seller debts list instead\./);
  assert.equal(db.table('FeeRecovery').get('FEE-old-deal')!.status, 'OPEN');
});

test('a staff refund no longer carries a choice about the payment fee', async () => {
  db.seed('Agreement', { id: 'deal', status: 'IN_PROGRESS', amount: 5000, senderId: 'buyer', recipientId: 'seller', adminFeeToBuyer: true, adminRecoverFee: true });
  db.seed('StaffMember', { ...db.table('StaffMember').get('staff')!, refundLimit: 1_000_000 });
  const done = await act('refund.issue', 'FINANCE_OPS', { agreementId: 'deal', reason: 'ADMIN', feeToBuyer: true, recoverFromSeller: true });
  assert.equal(done.ok, true);
  const a = db.table('Agreement').get('deal')!;
  assert.deepEqual([a.status, a.cancelReason, a.statusReason, a.adminFeeToBuyer, a.adminRecoverFee], ['CANCELLED', 'ADMIN', 'CANCEL:ADMIN', null, null]);
  assert.deepEqual(JSON.parse(db.rows('AdminAuditLog').find(r => r.action === 'refund.issue')!.after), { reason: 'ADMIN' });
  assert.equal(db.rows('FeeRecovery').length, 0);
});

test('vendor AI admin operations require active super admin, reason and audited Lambda invocation', async () => {
  const old = LambdaClient.prototype.send;
  const prior=process.env.VENDOR_AI_FUNCTION;
  const invocations:any[]=[];
  process.env.VENDOR_AI_FUNCTION='vendor-worker-test';
  (LambdaClient.prototype as any).send=async(command:any)=>{
    assert.ok(command instanceof InvokeCommand);
    assert.ok(command.input.Payload);
    invocations.push(JSON.parse(Buffer.from(command.input.Payload as Uint8Array).toString('utf8')));
    return {Payload:Buffer.from(JSON.stringify({enabled:false}))};
  };
  try {
    await assert.rejects(act('vendorAi.operate','SUPERVISOR',{operation:'switch',enabled:false}),/FORBIDDEN/);
    assert.equal(invocations.length,0);
    const result=await act('vendorAi.operate','SUPER_ADMIN',{operation:'switch',enabled:false});
    assert.equal(result.ok,true);assert.equal(invocations[0].action,'switch');
    assert.equal(invocations[0].payload.reason,'Checked with the customer');
    assert.ok(db.rows('AdminAuditLog').some(x=>x.action==='vendorAi.operate'));
    await assert.rejects(act('vendorAi.operate','SUPER_ADMIN',{operation:'arbitrary'}),/INVALID_OPERATION/);
  }finally{
    LambdaClient.prototype.send=old;
    if(prior===undefined)delete process.env.VENDOR_AI_FUNCTION;else process.env.VENDOR_AI_FUNCTION=prior;
  }
});

test('a new surname on a bank check: staff accept the proof and the account becomes the payout bank, or refuse it', async () => {
  const review = (id: string, extra: Record<string, unknown> = {}) => db.seed('BankCheck', { id, userId: 'ada', status: 'REVIEW', outcome: 'SURNAME_CHANGED', reference: `CLR-${id}`,
    senderAccountName: 'ADA BELLO', senderAccountNumber: '0123456789', senderBankCode: '058', senderAccountLast4: '6789', bankName: 'GTBank', proofKey: 'kyc/x/name-change/1.jpg', ...extra });
  review('bc1', { proofKey: null });
  await assert.rejects(act('bankCheck.decideName', 'RISK_ANALYST', { id: 'bc1', approve: true }), /NO_PROOF/);
  assert.equal(db.rows('PayoutDestination').length, 0);

  review('bc2');
  assert.equal((await act('bankCheck.decideName', 'RISK_ANALYST', { id: 'bc2', approve: true })).ok, true);
  const dest = db.rows('PayoutDestination')[0];
  assert.equal(dest.userId, 'ada');
  assert.equal(dest.nameAcceptedName, 'ADA BELLO');
  assert.equal(db.table('BankCheck').get('bc2')!.status, 'MATCHED');
  // Decided once only.
  await assert.rejects(act('bankCheck.decideName', 'RISK_ANALYST', { id: 'bc2', approve: true }), /NOT_IN_REVIEW/);

  review('bc3', { senderAccountNumber: '9999999999' });
  assert.equal((await act('bankCheck.decideName', 'RISK_ANALYST', { id: 'bc3', approve: false })).ok, true);
  assert.equal(db.table('BankCheck').get('bc3')!.status, 'MISMATCH');
  assert.equal(db.rows('PayoutDestination').length, 1);
  // Someone without identity review cannot decide.
  review('bc4');
  await assert.rejects(act('bankCheck.decideName', 'FINANCE_OPS', { id: 'bc4', approve: true }));
  assert.equal(db.table('BankCheck').get('bc4')!.status, 'REVIEW');
});

test('staff can decide only the dispute a deal is held for, never a withdrawn or older one', async () => {
  const base = { amount: 10_000, currency: 'NGN', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'] };
  db.seed('Agreement', { id: 'moved-on', ...base, status: 'FUNDED', activeDisputeId: null });
  db.seed('Dispute', { id: 'old', agreementId: 'moved-on', status: 'OPEN', raisedById: 'buyer', participants: ['buyer', 'seller'] });
  await assert.rejects(act('dispute.decide', 'SUPER_ADMIN', { disputeId: 'old', decision: 'RELEASE_TO_SELLER' }), /NOT_OPEN/);
  assert.equal(db.table('Agreement').get('moved-on')!.status, 'FUNDED', 'no payout was started');

  db.seed('Dispute', { id: 'withdrawn', agreementId: 'moved-on', status: 'DISMISSED', raisedById: 'buyer', participants: ['buyer', 'seller'] });
  await assert.rejects(act('dispute.decide', 'SUPER_ADMIN', { disputeId: 'withdrawn', decision: 'REFUND_BUYER' }), /ALREADY_DECIDED/);

  db.seed('Agreement', { id: 'second', ...base, status: 'DISPUTED', activeDisputeId: 'newer' });
  db.seed('Dispute', { id: 'first', agreementId: 'second', status: 'OPEN', raisedById: 'buyer', participants: ['buyer', 'seller'] });
  await assert.rejects(act('dispute.decide', 'SUPER_ADMIN', { disputeId: 'first', decision: 'REFUND_BUYER' }), /NOT_OPEN/, 'an earlier case on a deal now held for another');

  for (const id of ['buyer', 'seller']) db.seed('User', { id, firstName: id, lastName: 'Test', phoneNumber: '+2348030000000', trustScore: 50 });
  db.seed('Agreement', { id: 'held', ...base, status: 'DISPUTED', activeDisputeId: 'live' });
  db.seed('Dispute', { id: 'live', agreementId: 'held', status: 'OPEN', raisedById: 'buyer', participants: ['buyer', 'seller'] });
  await act('dispute.decide', 'SUPER_ADMIN', { disputeId: 'live', decision: 'RELEASE_TO_SELLER' });
  assert.equal(db.table('Agreement').get('held')!.status, 'PROCESSING_RELEASE');
  assert.equal(db.table('Dispute').get('live')!.status, 'RESOLVED');
});

test('an insider-risk alert about a staff member is reviewed by someone else', async () => {
  db.seed('ExceptionCase', { id: 'about-me', kind: 'INSIDER_RISK', severity: 'HIGH', status: 'OPEN', userId: 'staff', summary: 'Sensitive staff action outside shift' });
  await assert.rejects(act('exception.update', 'SUPER_ADMIN', { id: 'about-me', status: 'RESOLVED', resolution: 'Fine' }), /OWN_CASE/);
  await assert.rejects(act('exception.update', 'SUPER_ADMIN', { id: 'about-me', status: 'IN_PROGRESS', assigneeId: 'staff' }, 'boss'), /OWN_CASE/, 'nor handed to the person it is about');
  assert.equal(db.table('ExceptionCase').get('about-me')!.status, 'OPEN');
  await act('exception.update', 'SUPER_ADMIN', { id: 'about-me', status: 'RESOLVED', resolution: 'Checked with their manager' }, 'boss');
  assert.equal(db.table('ExceptionCase').get('about-me')!.status, 'RESOLVED');
  assert.equal(db.table('ExceptionCase').get('about-me')!.assigneeId, 'boss');
});
