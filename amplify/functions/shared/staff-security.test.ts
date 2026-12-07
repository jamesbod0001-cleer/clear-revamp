import test from 'node:test';
import assert from 'node:assert/strict';
import { validTimeZone, ipAllowed, offShift, staffSecurity, enforceLinkedAccount, staffSessionKey } from './staff-security';
import { FakeDb } from '../../test-support/fake-backend';

test('office networks validate IPv4, IPv6 and fail closed on absent or malformed ranges', () => {
  assert.equal(ipAllowed('10.2.3.4', ['10.2.0.0/16']), true);
  assert.equal(ipAllowed('10.3.3.4', ['10.2.0.0/16']), false);
  assert.equal(ipAllowed('2001:db8::12', ['2001:db8::/32']), true);
  for (const ranges of [[], ['10.2.0.0/'], ['10.2.0.0/33'], ['garbage'], ['10.2.0.0/16/1']]) assert.equal(ipAllowed('10.2.3.4', ranges), false);
  assert.equal(ipAllowed(undefined, ['10.2.0.0/16']), false);
});
test('staff shift boundaries use Lagos time including minutes and overnight shifts', () => {
  assert.equal(offShift('09:30–17:15', new Date('2026-11-01T08:29Z')), true);
  assert.equal(offShift('09:30–17:15', new Date('2026-11-01T08:30Z')), false);
  assert.equal(offShift('09:30–17:15', new Date('2026-11-01T16:15Z')), true);
  assert.equal(offShift('22:00–06:00', new Date('2026-11-01T23:00Z')), false);
  assert.equal(offShift('22:00–06:00', new Date('2026-11-01T12:00Z')), true);
  assert.equal(offShift('25:00–06:00'), true);
});
test('temporary permission requires exact independent approval, live reviewer and bounded expiry', async () => {
  const db = new FakeDb(); const now = Date.now();
  const staff = { id: 'staff', role: 'SUPPORT_AGENT', permissionOverrides: '{}' };
  db.seed('StaffMember', { id: 'reviewer', role: 'SUPER_ADMIN', status: 'ACTIVE' });
  db.seed('ApprovalRequest', { id: 'approval', action: 'access.grant', status: 'APPROVED', requestedById: 'staff', decidedById: 'reviewer', decidedAt: new Date(now).toISOString(), payload: JSON.stringify({ permission: 'refund.issue', minutes: 15 }) });
  db.seed('StaffAccessGrant', { id: 'approval', staffId: 'staff', permission: 'refund.issue', approvedById: 'reviewer', status: 'ACTIVE', expiresAt: new Date(now + 14 * 60000).toISOString() });
  const read = () => staffSecurity(db.client(), {}, staff, 'SUPPORT_AGENT' as any);
  assert.equal((await read()).overrides['refund.issue'], true);
  for (const patch of [{ status: 'PENDING' }, { decidedById: 'staff' }, { payload: JSON.stringify({ permission: 'refund.issue', minutes: 1 }) }]) {
    const original = { ...db.table('ApprovalRequest').get('approval')! }; db.seed('ApprovalRequest', { ...original, ...patch });
    assert.equal((await read()).overrides['refund.issue'], undefined); db.seed('ApprovalRequest', original);
  }
  staff.permissionOverrides = '{"refund.issue":false}';
  assert.equal((await read()).overrides['refund.issue'], false);
  staff.permissionOverrides = '{}'; db.seed('StaffMember', { id: 'reviewer', role: 'SUPER_ADMIN', status: 'SUSPENDED' });
  assert.equal((await read()).overrides['refund.issue'], undefined);
});
test('linked account guard blocks self, shared bank, identity and registered installation', async () => {
  for (const signal of ['self', 'bank', 'identity', 'device']) {
    const db = new FakeDb(), target = signal === 'self' ? 'employee' : 'customer';
    if (signal === 'bank') for (const userId of ['employee', target]) db.seed('PayoutDestination', { id: userId, userId, bankCode: '001', accountNumber: '1234567890' });
    if (signal === 'identity') for (const userId of ['employee', target]) db.seed('IdentityVerification', { id: userId, userId, status: 'VERIFIED', canonicalHash: 'same' });
    if (signal === 'device') for (const id of ['employee', target]) db.seed('User', { id, deviceInstallationHash: 'same' });
    await assert.rejects(enforceLinkedAccount(db.client(), { id: 'employee' }, 'account.freeze', { userId: target }), /LINKED_ACCOUNT/);
  }
  assert.throws(() => staffSessionKey({ identity: { sub: 'staff', claims: {} } }), /REAUTH_REQUIRED/);
  assert.notEqual(staffSessionKey({ identity: { sub: 'a', claims: { origin_jti: 'session' } } }), staffSessionKey({ identity: { sub: 'b', claims: { origin_jti: 'session' } } }));
});

test('shifts are read in each staff member\'s own time zone, with daylight saving', () => {
  // 14:00 UTC is 09:00 in New York in winter (EST) and 15:00 in Lagos.
  assert.equal(offShift('09:00–17:00', new Date('2026-12-01T14:00Z'), 'America/New_York'), false);
  assert.equal(offShift('09:00–17:00', new Date('2026-12-01T13:59Z'), 'America/New_York'), true);
  // In July New York is on EDT (UTC-4): 13:00 UTC is 09:00 there.
  assert.equal(offShift('09:00–17:00', new Date('2026-07-01T13:00Z'), 'America/New_York'), false);
  // 22:30 UTC is 23:30 in Lagos (off shift) and 14:30 in Los Angeles (on shift).
  assert.equal(offShift('09:00–17:00', new Date('2026-12-01T22:30Z'), 'America/Los_Angeles'), false);
  assert.equal(offShift('09:00–17:00', new Date('2026-12-01T22:30Z')), true);
  // Unknown zones fall back to Lagos rather than disabling the check.
  assert.equal(offShift('09:30–17:15', new Date('2026-11-01T08:30Z'), 'Not/AZone'), false);
  assert.equal(validTimeZone('America/New_York'), true);
  assert.equal(validTimeZone('Mars/Base'), false);
  assert.equal(validTimeZone('EST; drop'), false);
});
