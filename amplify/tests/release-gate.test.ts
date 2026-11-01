import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/client-write/handler');
const call = (action: string, input: any, sub = 'buyer') => handler({ identity: { sub }, arguments: { action, input: JSON.stringify(input) } });
function seed() {
  db.tables.clear();
  db.seed('Agreement', { id: 'a', status: 'READY_FOR_RELEASE', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], disbursementType: 'ONE_TIME' });
  db.seed('Milestone', { id: 'm', agreementId: 'a', status: 'READY_FOR_RELEASE', participants: ['buyer', 'seller'] });
}
test('generic agreement and milestone writes cannot bypass release authentication', async () => {
  seed();
  await assert.rejects(call('updateAgreement', { id: 'a', status: 'PROCESSING_RELEASE' }), /REAUTH_REQUIRED/);
  await assert.rejects(call('updateMilestone', { id: 'm', status: 'PROCESSING_RELEASE' }), /REAUTH_REQUIRED/);
  assert.equal(db.rows('Agreement')[0].status, 'READY_FOR_RELEASE');
  assert.equal(db.rows('Milestone')[0].status, 'READY_FOR_RELEASE');
});
test('release gateway rejects non-buyers, unauthenticated callers and missing reauthentication without moving money', async () => {
  seed();
  await assert.rejects(call('releaseFunds', { agreementId: 'a' }, 'seller'), /FORBIDDEN/);
  await assert.rejects(call('releaseFunds', { agreementId: 'a' }, ''), /UNAUTHENTICATED/);
  await assert.rejects(call('releaseFunds', { agreementId: 'a' }), /REAUTH_REQUIRED/);
  assert.equal(db.rows('Agreement')[0].status, 'READY_FOR_RELEASE');
  assert.equal(db.rows('Payout').length, 0);
});
