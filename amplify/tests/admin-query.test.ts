import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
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
