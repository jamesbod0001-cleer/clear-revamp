import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { applyRiderOp } from '../functions/shared/rider-ops';
import { stopPickup } from '../functions/shared/wrong-rider';
import { scamWeek } from '../functions/shared/scam-shield';
import { reportSuspiciousLink } from '../functions/shared/chat-report';

const db = new FakeDb();
const client = db.client() as any;

beforeEach(() => db.tables.clear());

test('"This is not my rider" stops the pickup: the rider can no longer record it, and support is alerted once', async () => {
  db.seed('Shipment', { id: 's', agreementId: 'a', method: 'RIDER', status: 'BOOKED', riderPhone: '+2348035551234', riderRef: 'ABC123', sellerId: 'seller', buyerId: 'buyer', participants: ['buyer', 'seller'] });
  db.seed('Agreement', { id: 'a', shortCode: 'K7P2', recipientId: 'seller', status: 'IN_PROGRESS', activeShipmentId: 's' });
  const s = db.table('Shipment').get('s')!;
  await stopPickup(client, s, db.table('Agreement').get('a')!, 'seller');
  await stopPickup(client, db.table('Shipment').get('s')!, db.table('Agreement').get('a')!, 'seller');
  assert.equal(db.rows('ExceptionCase').filter((c: any) => c.id === 'WRONG-RIDER-s').length, 1);
  assert.ok(db.table('Shipment').get('s')!.issueOpenAt);
  const said = await applyRiderOp(client, db.table('Shipment').get('s')!, '1', undefined, 'RIDER_SMS', 'k');
  assert.match(said, /stopped by the seller/);
  assert.equal(db.table('Shipment').get('s')!.status, 'BOOKED');
});

test('scams this week: counts only, from the last seven days, removed reports left out', async () => {
  const now = Date.parse('2026-12-21T12:00:00Z');
  const at = (days: number) => new Date(now - days * 86400000).toISOString();
  db.seed('ScamReport', { id: 'r1', subjectType: 'PHONE', subjectKey: 'PHONE:+2348030000001', createdAt: at(1) });
  db.seed('ScamReport', { id: 'r2', subjectType: 'ACCOUNT', subjectKey: 'ACCOUNT:0123456789', createdAt: at(2) });
  db.seed('ScamReport', { id: 'r3', subjectType: 'HANDLE', subjectKey: 'HANDLE:fakeshop', createdAt: at(3), removedAt: at(2) });
  db.seed('ScamReport', { id: 'r4', subjectType: 'PHONE', subjectKey: 'PHONE:+2348030000002', createdAt: at(9) });
  const w = await scamWeek(client, now);
  assert.equal(w.reports, 2);
  assert.deepEqual(w.byType, { PHONE: 1, ACCOUNT: 1, HANDLE: 0 });
  assert.ok(!JSON.stringify(w).includes('0123456789'), 'no numbers are returned');
});

test('a suspicious link report opens one high-priority case per person and link', async () => {
  await reportSuspiciousLink(client, 'ip-hash', { url: 'https://cleer-ng.com/a/K7P2QX', note: 'sent on WhatsApp' });
  await reportSuspiciousLink(client, 'ip-hash', { url: 'https://CLEER-NG.com/a/K7P2QX' });
  const cases = db.rows('ExceptionCase');
  assert.equal(cases.length, 1);
  assert.equal(cases[0].kind, 'SUSPICIOUS_LINK');
  assert.equal(cases[0].severity, 'HIGH');
  await assert.rejects(reportSuspiciousLink(client, 'ip-hash', { url: 'hello' }));
});
