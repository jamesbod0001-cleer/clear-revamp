import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

const db = new FakeDb();

/** How many times each table was read from its first row. */
const scans = new Map<string, number>();
/** A filtered list() is a table scan: each call reads the next few rows and only then applies the filter. */
function scanPagedClient(pageSize: number) {
  const base = db.client();
  return { ...base, models: new Proxy({}, { get: (_t, name: string) => {
    const model = db.model(name);
    return new Proxy(model, { get: (target: any, prop: string) => prop !== 'list' ? target[prop] : async (args: any = {}) => {
      const rows = db.rows(name), start = Number(args.nextToken ?? 0);
      if (!args.nextToken) scans.set(name, (scans.get(name) ?? 0) + 1);
      const matching: any[] = (await target.list({ filter: args.filter })).data;
      return { data: rows.slice(start, start + pageSize).filter(r => matching.includes(r)), nextToken: start + pageSize < rows.length ? String(start + pageSize) : null };
    } });
  } }) };
}
(globalThis as any).__fakeClient = scanPagedClient(2);
const { handler } = await import('../functions/admin-query/handler');
const query = async (view: string, role: string, params: unknown = {}) => JSON.parse(await (handler as any)({
  identity: { sub: 'staff', groups: [role] }, arguments: { view, params: JSON.stringify(params) },
}));
const filler = (table: string, n: number, row: Record<string, unknown>) => { for (let i = 0; i < n; i++) db.seed(table, { id: `${table}-filler-${i}`, ...row }); };

beforeEach(() => {
  db.tables.clear();
  db.seed('StaffMember', { id: 'staff', name: 'Staff', status: 'ACTIVE' });
});

test('the disputes queue shows an open dispute wherever it sits in the table', async () => {
  filler('Dispute', 7, { status: 'RESOLVED', agreementId: 'x' });
  db.seed('Dispute', { id: 'open', status: 'OPEN', agreementId: 'a' });
  assert.deepEqual((await query('disputes', 'SUPPORT_AGENT', { status: 'OPEN' })).map((d: any) => d.id), ['open']);
  assert.equal((await query('disputes', 'SUPPORT_AGENT')).length, 8);
});

test('the checks queue lists every business check that is waiting', async () => {
  filler('BusinessVerification', 5, { status: 'APPROVED', userId: 'x' });
  db.seed('BusinessVerification', { id: 'new', status: 'SUBMITTED', userId: 'u1' });
  db.seed('BusinessVerification', { id: 'looking', status: 'UNDER_REVIEW', userId: 'u2' });
  const queue = await query('kycQueue', 'RISK_ANALYST');
  assert.deepEqual(queue.business.map((b: any) => b.id).sort(), ['looking', 'new']);
});

test('a deal shows its full history and, when a payout is held, the seller’s saved accounts without their numbers', async () => {
  filler('StatusHistory', 6, { entityId: 'other' });
  db.seed('StatusHistory', { id: 'h1', entityId: 'a', status: 'FUNDED' });
  db.seed('Agreement', { id: 'a', status: 'IN_PROGRESS', payoutHold: true, payoutHoldReason: 'PAYOUT_FAILED', recipientId: 'seller', recipientAccountNumber: '0123456789', recipientBankCode: '058' });
  db.seed('Milestone', { id: 'm', agreementId: 'a', status: 'PROCESSING_RELEASE' });
  filler('PayoutDestination', 3, { userId: 'someone-else', accountNumber: undefined, bankCode: '011' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', bankName: 'GTBank', userId: 'seller' });
  db.seed('PayoutDestination', { accountNumber: '1111119999', bankCode: '044', bankName: 'Access', userId: 'seller' });
  const deal = await query('transaction', 'FINANCE_OPS', { id: 'a' });
  assert.deepEqual(deal.history.map((h: any) => h.id), ['h1']);
  assert.deepEqual(deal.payoutHeld.accounts, [
    { bank: 'GTBank', bankCode: '058', last4: '6789', current: true },
    { bank: 'Access', bankCode: '044', last4: '9999', current: false },
  ]);
  assert.doesNotMatch(JSON.stringify(deal), /0123456789|1111119999/);
  // Staff who cannot retry payouts are not shown the seller's accounts.
  assert.equal((await query('transaction', 'SUPPORT_AGENT', { id: 'a' })).payoutHeld, null);
  // No payout is waiting once the milestone is no longer being released.
  db.seed('Milestone', { id: 'm', agreementId: 'a', status: 'RELEASED' });
  assert.equal((await query('transaction', 'FINANCE_OPS', { id: 'a' })).payoutHeld, null);
});

test('a cancellation review shows what the buyer paid, the chat count and all open fee recoveries', async () => {
  filler('Transaction', 6, { agreementId: 'other', status: 'SUCCESSFUL', amount: 1 });
  db.seed('Transaction', { id: 't', agreementId: 'a', status: 'SUCCESSFUL', amount: 75_000, paymentMethodType: 'card' });
  filler('AgreementMessage', 25, { agreementId: 'other' });
  db.seed('AgreementMessage', { id: 'm', agreementId: 'a', body: 'Hello' });
  filler('FeeRecovery', 5, { status: 'WAIVED', amount: 10 });
  db.seed('FeeRecovery', { id: 'f', status: 'OPEN', amount: 500, sellerId: 's', agreementId: 'a' });
  db.seed('Agreement', { id: 'a', cancelRequestStatus: 'REVIEW', amount: 75_000, senderId: 'buyer', recipientId: 'seller', cancelRequestedById: 'buyer' });
  const out = await query('cancellations', 'FINANCE_OPS');
  assert.equal(out.review[0].paid, 75_000);
  assert.equal(out.review[0].chatCount, 1);
  assert.equal(out.feeRecoveries.open, 1);
  assert.equal(out.feeRecoveries.openAmount, 500);
});

test('several cancellations in review never read the whole payments table, and each shows its own payment', async () => {
  filler('Transaction', 9, { agreementId: 'other', status: 'SUCCESSFUL', amount: 1 });
  for (const [id, amount] of [['a', 60_000], ['b', 80_000], ['c', 90_000]] as const) {
    db.seed('Agreement', { id, cancelRequestStatus: 'REVIEW', amount, senderId: 'buyer', recipientId: 'seller', cancelRequestedById: 'buyer' });
    db.seed('Transaction', { id: `failed-${id}`, agreementId: id, status: 'FAILED', amount: 5 });
    if (id !== 'c') db.seed('Transaction', { id: `t-${id}`, agreementId: id, status: 'SUCCESSFUL', amount, paymentMethodType: 'transfer' });
  }
  scans.clear();
  const out = await query('cancellations', 'FINANCE_OPS');
  assert.deepEqual(Object.fromEntries(out.review.map((r: any) => [r.id, r.paid])), { a: 60_000, b: 80_000, c: 0 });
  assert.equal(out.review.find((r: any) => r.id === 'c').paidWith, null);
  assert.equal(scans.get('Transaction'), undefined); // each deal's payments by index
  // Nothing in review: the payments table is not read at all.
  for (const id of ['a', 'b', 'c']) db.seed('Agreement', { id, cancelRequestStatus: 'APPROVED' });
  scans.clear();
  assert.deepEqual((await query('cancellations', 'FINANCE_OPS')).review, []);
  assert.equal(scans.get('Transaction'), undefined);
});

test('requests past their 24 hours are not listed as waiting, and show as expired to the person who asked', async () => {
  const past = new Date(Date.now() - 1000).toISOString(), future = new Date(Date.now() + 3_600_000).toISOString();
  db.seed('ApprovalRequest', { id: 'old', requestedById: 'staff', action: 'user.unfreeze', status: 'PENDING', expiresAt: past });
  db.seed('ApprovalRequest', { id: 'stale', requestedById: 'staff', action: 'user.unfreeze', status: 'APPROVED', expiresAt: past });
  db.seed('ApprovalRequest', { id: 'live', requestedById: 'staff', action: 'user.unfreeze', status: 'PENDING', expiresAt: future });
  db.seed('ApprovalRequest', { id: 'ready', requestedById: 'staff', action: 'user.unfreeze', status: 'APPROVED', expiresAt: future });
  assert.deepEqual((await query('team', 'SUPERVISOR')).approvals.map((a: any) => a.id), ['live']);
  const mine = Object.fromEntries((await query('myApprovals', 'FINANCE_OPS')).map((a: any) => [a.id, a.status]));
  assert.deepEqual(mine, { old: 'EXPIRED', stale: 'EXPIRED', live: 'PENDING', ready: 'APPROVED' });
});

test('the activity log returns the newest entries, not whichever rows the table gives first', async () => {
  for (let i = 0; i < 320; i++) db.seed('AdminAuditLog', { id: `log-${i}`, actorId: 'staff', action: 'refund.issue', createdAt: new Date(Date.UTC(2026, 0, 1, 0, i)).toISOString() });
  const rows = await query('audit', 'SUPERVISOR');
  assert.equal(rows.length, 300);
  assert.equal(rows[0].id, 'log-319');
  assert.equal(rows.at(-1).id, 'log-20');
});
