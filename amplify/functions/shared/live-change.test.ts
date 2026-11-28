import test from 'node:test';
import assert from 'node:assert/strict';
import { liveChange, publishChange } from './live-change';
import { FakeDb } from '../../test-support/fake-backend';

test('change metadata is scoped to both parties and excludes sensitive record contents', async () => {
  const db = new FakeDb(); db.seed('Agreement', { id: 'a', participants: ['buyer', 'seller'] });
  const change = await liveChange(db.client(), 'Shipment', { id: 's', agreementId: 'a', riderPhone: '+2348030000000', lat: 6, amount: 20000, note: 'private', participants: ['buyer', 'seller'] }, {}, 'event1', 100000);
  assert.deepEqual(change.participants, ['buyer', 'seller']);
  assert.deepEqual(Object.keys(change).sort(), ['id', 'kind', 'entityId', 'agreementId', 'participants', 'createdAt', 'expiresAt'].sort());
  assert.equal(change.expiresAt, 86500);
  assert.equal(JSON.stringify(change).includes('private'), false);
});
test('evidence/messages resolve the agreement while staff changes remain admin only', async () => {
  const db = new FakeDb(); db.seed('Agreement', { id: 'a', participants: ['buyer', 'seller'] }); db.seed('Dispute', { id: 'd', agreementId: 'a' });
  const evidence = await liveChange(db.client(), 'DisputeEvidence', { id: 'e', disputeId: 'd' }, {}, 'ev');
  assert.equal(evidence.agreementId, 'a'); assert.deepEqual(evidence.participants, ['buyer', 'seller']);
  const staff = await liveChange(db.client(), 'StaffMember', { id: 'staff', userId: 'customer', email: 'private@example.com' }, {}, 'staff');
  assert.deepEqual(staff.participants, []); assert.equal(staff.entityId, 'staff');
});
test('stream retries are idempotent and publication failures are not acknowledged', async () => {
  const db = new FakeDb(); const change = await liveChange(db.client(), 'User', { id: 'buyer' }, {}, 'ev');
  await publishChange(db.client(), change); await publishChange(db.client(), change);
  assert.equal(db.rows('LiveChange').length, 1);
  const client = { models: { LiveChange: { create: async () => ({ errors: ['unavailable'] }), get: async () => ({ data: null }) } } };
  await assert.rejects(publishChange(client, change), /publication failed/);
});
test('delete and ownership-change notices invalidate previous participants without record contents', async () => {
  const db = new FakeDb();
  const change = await liveChange(db.client(), 'Agreement', {}, { id: 'a', participants: ['buyer', 'seller'], amount: 100 }, 'delete');
  assert.deepEqual(change.participants, ['buyer', 'seller']); assert.equal(change.entityId, 'a');
});

test('risk learning records never publish customer participants or evidence', async () => {
  const db = new FakeDb();
  for (const kind of ['RiskAssessment', 'RiskLabel', 'RiskLabelReview']) {
    const result = await liveChange(db.client(), kind, { id: 'r', userId: 'buyer', participants: ['buyer'], notes: 'private evidence' }, {}, kind);
    assert.deepEqual(result.participants, []);
    assert.doesNotMatch(JSON.stringify(result), /private evidence/);
  }
});

test('external WhatsApp inbox changes are staff-only even if contact data resembles a customer identity', async () => {
  const db = new FakeDb();
  for (const kind of ['SupportThread', 'SupportMessage']) {
    const change = await liveChange(db.client(), kind, { id: 'external', channel: 'WHATSAPP', userId: 'buyer', participants: ['buyer'], text: 'private' }, {}, kind);
    assert.deepEqual(change.participants, []);
    assert.doesNotMatch(JSON.stringify(change), /private/);
  }
});
