import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { CostStore } from '../test-support/cost-store';
import { projectOverview } from '../functions/shared/overview-rollup';
import { FakeDb } from '../test-support/fake-backend';
import { canViewAdmin } from '../functions/shared/admin-view-permissions';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/admin-query/handler');
const query = (view: string, role: string, params: unknown = {}) => (handler as any)({
  identity: { sub: 'staff', groups: [role] }, arguments: { view, params: JSON.stringify(params) },
});
beforeEach(() => {
  db.tables.clear();
  db.seed('StaffMember', { id: 'staff', name: 'Staff', status: 'ACTIVE' });
});

test('a support agent cannot bypass the UI to fetch identity, risk or staff data', async () => {
  for (const view of ['kycQueue', 'user', 'team', 'audit', 'insiderRisk', 'cancellations']) {
    await assert.rejects(query(view, 'SUPPORT_AGENT', { id: 'customer' }), /FORBIDDEN/);
  }
});

test('finance has dispute read access without gaining support or KYC access', async () => {
  assert.deepEqual(JSON.parse(await query('disputes', 'FINANCE_OPS')), []);
  await assert.rejects(query('support', 'FINANCE_OPS'), /FORBIDDEN/);
  await assert.rejects(query('kycQueue', 'FINANCE_OPS'), /FORBIDDEN/);
});

test('permission overrides are enforced on direct view and document requests', async () => {
  db.seed('StaffMember', { id: 'staff', status: 'ACTIVE', permissionOverrides: { 'kyc.review': false } });
  await assert.rejects(query('kycQueue', 'SUPER_ADMIN'), /FORBIDDEN/);
  await assert.rejects(query('fileUrl', 'SUPER_ADMIN', { key: 'kyc/customer/selfie.jpg', reveal: true, reason: 'Review identity' }), /FORBIDDEN/);
});

test('nested agreement and delivery fields are masked on direct requests', async () => {
  db.seed('Agreement', { id: 'a', recipientAccountNumber: '0123456789', invitedPhone: '+2348035551234', physicalDeliveryContext: { deliveryDetails: { driverPhoneNumber: '+2348035551234' } } });
  const result = JSON.parse(await query('transaction', 'SUPPORT_AGENT', { id: 'a' }));
  const raw = JSON.stringify(result);
  assert.doesNotMatch(raw, /0123456789|2348035551234/);
  assert.equal(result.agreement.recipientAccountNumber, '••••6789');
});

test('a reveal requires permission, a reason and a successful audit before full data is returned', async () => {
  db.seed('Agreement', { id: 'a', recipientAccountNumber: '0123456789', tokenHash: 'never-return' });
  await assert.rejects(query('transaction', 'SUPPORT_AGENT', { id: 'a', reveal: true, reason: 'Review payment' }), /FORBIDDEN/);
  await assert.rejects(query('transaction', 'SUPER_ADMIN', { id: 'a', reveal: true }), /REASON_REQUIRED/);
  const result = JSON.parse(await query('transaction', 'SUPER_ADMIN', { id: 'a', reveal: true, reason: 'Review payment' }));
  assert.equal(result.agreement.recipientAccountNumber, '0123456789');
  assert.equal(result.agreement.tokenHash, undefined);
  assert.equal(db.rows('AdminAuditLog').at(-1)!.reason, 'Review payment');
});

test('view policy denies unknown views and recognizes risk delivery access', () => {
  assert.equal(canViewAdmin('SUPER_ADMIN', 'toString'), false);
  assert.equal(canViewAdmin(null, 'overview'), false);
  assert.equal(canViewAdmin('RISK_ANALYST', 'deliveries'), true);
  assert.equal(canViewAdmin('FINANCE_OPS', 'shipment'), false);
});

test('Ava staff agents enforce permission boundaries on direct API requests', async () => {
  // The operations copilot now also serves support and dispute staff (it reads only what their role may see).
  assert.equal(canViewAdmin('SUPPORT_AGENT', 'avaOperations'), true);
  assert.equal(canViewAdmin('SUPPORT_AGENT', 'avaOperations', { 'support.reply': false }), false);
  await assert.rejects(query('avaRisk', 'FINANCE_OPS'), /FORBIDDEN/);
  assert.equal(canViewAdmin('FINANCE_OPS', 'avaOperations'), true);
  assert.equal(canViewAdmin('RISK_ANALYST', 'avaRisk'), true);
  db.seed('StaffMember', { id: 'staff', status: 'ACTIVE', permissionOverrides: { 'risk.manage': false } });
  await assert.rejects(query('avaRisk', 'RISK_ANALYST'), /FORBIDDEN/);
});

 test('shadow risk data requires explicit risk permission', async () => {
  for (const view of ['riskAssessments', 'riskAssessment']) {
    await assert.rejects(query(view, 'SUPPORT_AGENT', { id: 'a' }), /FORBIDDEN/);
    await assert.rejects(query(view, 'FINANCE_OPS', { id: 'a' }), /FORBIDDEN/);
  }
  assert.equal(canViewAdmin('RISK_ANALYST', 'riskAssessments'), true);
  db.seed('StaffMember', { id: 'staff', status: 'ACTIVE', permissionOverrides: { 'risk.manage': false } });
  await assert.rejects(query('riskAssessments', 'RISK_ANALYST'), /FORBIDDEN/);
});

test('support inbox separates external WhatsApp conversations and blocks unconfigured outbound replies', async () => {
  db.seed('SupportThread', { id: 'native', userId: 'customer', status: 'WAITING_HUMAN', createdAt: '2026-11-13T10:00:00Z' });
  db.seed('SupportThread', { id: 'wa_external', userId: 'external-whatsapp', channel: 'WHATSAPP', status: 'WAITING_HUMAN', createdAt: '2026-11-13T11:00:00Z' });
  const native = JSON.parse(await query('support', 'SUPPORT_AGENT'));
  const external = JSON.parse(await query('support', 'SUPPORT_AGENT', { channel: 'WHATSAPP' }));
  assert.deepEqual(native.map((r: any) => r.id), ['native']);
  assert.deepEqual(external.map((r: any) => r.id), ['wa_external']);
  const thread = JSON.parse(await query('supportThread', 'SUPPORT_AGENT', { id: 'wa_external' }));
  assert.match(thread.replyBlocked, /not enabled/);
  await assert.rejects(query('support', 'FINANCE_OPS', { channel: 'WHATSAPP' }), /FORBIDDEN/);
});

test('transactions include agreements beyond empty scan pages and search handles older incomplete rows', async () => {
  const original = db.model;
  const tokens: unknown[] = [];
  db.model = function(name: string) {
    const model = original.call(this, name);
    if (name === 'Agreement') model.list = async (args: any) => {
      tokens.push(args.nextToken);
      return args.nextToken ? { data: [{ id: 'a', shortCode: 'CL123', description: null, amount: 500, status: 'DRAFT', createdAt: '2026-11-13T10:00:00Z' }], nextToken: null }
        : { data: [], nextToken: 'second-page' };
    };
    return model;
  };
  try {
    const rows = JSON.parse(await query('transactions', 'SUPPORT_AGENT', { q: ' cl123 ' }));
    assert.deepEqual(rows.map((r: any) => r.id), ['a']);
    assert.deepEqual(tokens, [undefined, 'second-page']);
  } finally { db.model = original; }
});

test('transactions surface read failures instead of showing a false empty list', async () => {
  const original = db.model;
  db.model = function(name: string) {
    const model = original.call(this, name);
    if (name === 'Agreement') model.list = async () => ({ data: [], errors: [{ message: 'Read failed' }] });
    return model;
  };
  try { await assert.rejects(query('transactions', 'SUPPORT_AGENT'), /List failed/); }
  finally { db.model = original; }
});

test('overview defaults to all time so older customer agreements are not presented as no activity', async () => {
  db.seed('Agreement', { id: 'old', shortCode: 'OLDER', amount: 500, status: 'CANCELLED', createdAt: '2020-01-01T00:00:00Z' });
  db.seed('StatusHistory', { id: 'history', entityType: 'AGREEMENT', entityId: 'old', oldStatus: 'FUNDED', newStatus: 'CANCELLED', createdAt: '2020-01-02T00:00:00Z' });
  const store=new CostStore(),tables={projection:'projection',aggregate:'aggregate'};
  store.rows.set(store.key('projection',{id:'META'}),{id:'META',ready:true,version:0});
  Object.assign((globalThis as any).__fakeClient,{overviewStore:store,overviewTables:tables});
  await projectOverview('Agreement',db.rows('Agreement')[0],{},undefined,'',store,tables,['FUNDED','CANCELLED']);
  const result = JSON.parse(await query('overview', 'SUPPORT_AGENT'));
  assert.equal(result.analytics.days, 0); assert.equal(result.analytics.agreementCount, 1);
  assert.equal(result.analytics.funnel.find((s: any) => s.stage === 'funded').count, 1);
  const recent = JSON.parse(await query('overview', 'SUPPORT_AGENT', { days: 7 }));
  assert.equal(recent.analytics.agreementCount, 0);
  assert.equal(recent.disputesReplyOverdue, 0);
});

test('Admin-Overview: open disputes whose reply time has passed are counted when the overview is read', async () => {
  const past = new Date(Date.now() - 3600_000).toISOString(), future = new Date(Date.now() + 3600_000).toISOString();
  db.seed('Dispute', { id: 'd1', agreementId: 'a', raisedById: 'b', reason: 'x', description: 'x', status: 'OPEN', stage: 'AWAITING_RESPONSE', respondBy: past });
  db.seed('Dispute', { id: 'd2', agreementId: 'a', raisedById: 'b', reason: 'x', description: 'x', status: 'UNDER_REVIEW', stage: 'AWAITING_RESPONSE', respondBy: past });
  db.seed('Dispute', { id: 'd3', agreementId: 'a', raisedById: 'b', reason: 'x', description: 'x', status: 'OPEN', stage: 'AWAITING_RESPONSE', respondBy: future });
  db.seed('Dispute', { id: 'd4', agreementId: 'a', raisedById: 'b', reason: 'x', description: 'x', status: 'OPEN', stage: 'IN_REVIEW', respondBy: past });
  db.seed('Dispute', { id: 'd5', agreementId: 'a', raisedById: 'b', reason: 'x', description: 'x', status: 'RESOLVED', stage: 'DECIDED', respondBy: past });
  const store=new CostStore(),tables={projection:'projection',aggregate:'aggregate'};
  store.rows.set(store.key('projection',{id:'META'}),{id:'META',ready:true,version:0});
  Object.assign((globalThis as any).__fakeClient,{overviewStore:store,overviewTables:tables});
  const result = JSON.parse(await query('overview', 'SUPPORT_AGENT'));
  assert.equal(result.disputesReplyOverdue, 2);
});

test('customer registration views respect a revoked customer-read permission before native access', async () => {
  db.seed('StaffMember', { id: 'staff', status: 'ACTIVE', permissionOverrides: { 'customers.read': false } });
  await assert.rejects(query('customers', 'SUPER_ADMIN'), /FORBIDDEN/);
  await assert.rejects(query('customerJourney', 'SUPPORT_AGENT', { id: 'customer' }), /FORBIDDEN/);
});

test('the user view leaves out legal names, identity hashes and selfie keys unless revealed', async () => {
  db.seed('User', { id: 'customer', firstName: 'Ada', phoneNumber: '+2348035551234' });
  db.seed('IdentityVerification', { id: 'iv', userId: 'customer', ninLast4: '1234', status: 'VERIFIED', legalFirstName: 'Adaeze', legalLastName: 'Okonkwo',
    ninHash: 'hash-1', canonicalHash: 'hash-2', selfieKey: 'kyc/customer/selfie.jpg', createdAt: '2026-11-01T00:00:00Z' });
  db.seed('Storefront', { id: 'st', ownerId: 'customer', handle: 'ada-shop', name: 'Ada Shop', status: 'LIVE', nearbyLatitude: 6.5 });
  const raw = await query('user', 'SUPER_ADMIN', { id: 'customer' });
  assert.doesNotMatch(raw, /Adaeze|Okonkwo|hash-1|hash-2|selfie/);
  const result = JSON.parse(raw);
  assert.equal(result.verifications[0].ninLast4, '1234');
  assert.deepEqual(result.storefront, { id: 'st', handle: 'ada-shop', name: 'Ada Shop', status: 'LIVE' });
});
