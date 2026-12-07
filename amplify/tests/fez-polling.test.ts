import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { syncTrackedShipments } from '../functions/shared/courier-status';

const db = new FakeDb(); const client: any = db.client();
const seed = (id: string, ref: string, extra: any = {}) => {
  db.seed('Agreement', { id: `a-${id}`, status: 'IN_PROGRESS', activeShipmentId: id, senderId: 'b', recipientId: 's', participants: ['b', 's'], amount: 50000 });
  db.seed('Shipment', { id, agreementId: `a-${id}`, method: 'COURIER', provider: 'fez', providerRef: ref, status: 'BOOKED', participants: ['b', 's'], createdAt: `2026-11-26T0${id.length}:00:00Z`, ...extra });
};
beforeEach(() => db.tables.clear());

test('polling moves Fez shipments forward from the real status, and ignores other couriers', async () => {
  seed('s1', '3VBR26112632');
  db.seed('Shipment', { id: 'other', agreementId: 'x', method: 'COURIER', provider: 'shipbubble', providerRef: 'SB1', status: 'BOOKED', participants: [] });
  const asked: string[] = [];
  await syncTrackedShipments(client, 'fez', { track: async ref => { asked.push(ref); return { providerRef: ref, status: 'PICKED_UP', occurredAt: '2026-11-26T05:00:00.000Z' }; } });
  assert.deepEqual(asked, ['3VBR26112632']);
  assert.equal(db.rows('Shipment').find((s: any) => s.id === 's1')?.status, 'PICKED_UP');
  assert.equal(db.rows('Shipment').find((s: any) => s.id === 'other')?.status, 'BOOKED');
});

test('one failed check does not stop the others, and the failure is still reported', async () => {
  seed('s1', 'BAD1'); seed('s22', 'GOOD2');
  await assert.rejects(syncTrackedShipments(client, 'fez', { track: async ref => {
    if (ref === 'BAD1') throw new Error('Fez timeout');
    return { providerRef: ref, status: 'IN_TRANSIT', occurredAt: '2026-11-26T05:00:00.000Z' };
  } }), /fez tracking updates failed/);
  assert.equal(db.rows('Shipment').find((s: any) => s.id === 's22')?.status, 'IN_TRANSIT');
});

test('a reply for a different order, or no news, changes nothing; the per-run cap is respected', async () => {
  seed('s1', 'REF1');
  await syncTrackedShipments(client, 'fez', { track: async () => ({ providerRef: 'SOMEONE-ELSE', status: 'DELIVERED', occurredAt: 'x' }) });
  await syncTrackedShipments(client, 'fez', { track: async () => null });
  assert.equal(db.rows('Shipment')[0].status, 'BOOKED');
  let calls = 0;
  seed('s22', 'REF2'); seed('s333', 'REF3');
  await syncTrackedShipments(client, 'fez', { track: async () => { calls++; return null; } }, 2);
  assert.equal(calls, 2);
});
