import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { FakeDb } from '../test-support/fake-backend';
import { checkHandoverCode } from '../functions/shared/handover-code';

process.env.HANDOVER_CODE_KEY = 'key';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/trusted-link/handler');
const token = 't'.repeat(32);
const call = (action: string, payload: any = {}) =>
  Promise.resolve(handler({ arguments: { token, action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})).then(r => JSON.parse(r as string));

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', firstName: 'Ada' });
  db.seed('User', { id: 'seller', firstName: 'Tunde' });
  db.seed('TrustedPerson', { id: 'tp', ownerId: 'buyer', agreementId: 'a', name: 'Kemi Obi', status: 'OPENED', canRelease: true, canReport: true,
    checks: ['match', 'works', 'damage'], tokenHash: createHash('sha256').update(token).digest('hex'), linkExpiresAt: new Date(Date.now() + 3600_000).toISOString() });
  db.seed('Agreement', { id: 'a', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], amount: 50000, description: 'Phone',
    status: 'IN_PROGRESS', activeShipmentId: 's', trustedPersonId: 'tp' });
  db.seed('Shipment', { id: 's', agreementId: 'a', method: 'RIDER', status: 'OUT_FOR_DELIVERY', participants: ['buyer', 'seller'] });
  db.seed('HandoverCode', { id: 's', hash: 'buyer-code-hash', attempts: 0 });
});

test('the code shown to a trusted person is the one the rider or seller can enter', async () => {
  const view = await call('revealCode');
  assert.match(view.handoverCode, /^\d{6}$/);
  assert.equal(await checkHandoverCode(db.client(), db.table('Shipment').get('s') as any, view.handoverCode, 'key'), 'OK');
});

test('approval confirms the handover and releases when nothing is held', async () => {
  await call('revealCode');
  await call('approve');
  assert.equal(db.table('Shipment').get('s')!.status, 'CONFIRMED');
  assert.equal(db.table('Agreement').get('a')!.status, 'PROCESSING_RELEASE');
  const ev = db.rows('DeliveryEvent').find(e => e.type === 'BUYER_CONFIRMED')!;
  assert.equal(ev.source, 'TRUSTED_PERSON');
  assert.equal(ev.actorId, 'TRUSTED:tp');
});

test('a trusted person cannot release past a risk hold, and the hold survives', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, autoReleaseBlocked: true, autoReleaseBlockReason: 'RISK_REVIEW' });
  await call('revealCode');
  await call('approve');
  const a = db.table('Agreement').get('a')!;
  assert.notEqual(a.status, 'PROCESSING_RELEASE');
  assert.equal(a.autoReleaseBlocked, true);
  assert.equal(a.autoReleaseBlockReason, 'RISK_REVIEW');
});

test('a report keeps an existing hold reason instead of replacing it', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, autoReleaseBlocked: true, autoReleaseBlockReason: 'RISK_REVIEW' });
  await call('report', { reason: 'Screen cracked', photoKeys: ['trusted/tp/1.jpg'] });
  assert.equal(db.table('Agreement').get('a')!.autoReleaseBlockReason, 'RISK_REVIEW');
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, autoReleaseBlocked: false, autoReleaseBlockReason: null });
  db.seed('TrustedPerson', { ...db.table('TrustedPerson').get('tp')!, status: 'OPENED' });
  await call('report', { reason: 'Screen cracked', photoKeys: ['trusted/tp/1.jpg'] });
  assert.equal(db.table('Agreement').get('a')!.autoReleaseBlockReason, 'TRUSTED_PERSON_REPORT');
});

test('a closed agreement cannot be approved', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'CANCELLED' });
  await call('revealCode');
  await assert.rejects(call('approve'), /NOT_ACTIVE/);
});
