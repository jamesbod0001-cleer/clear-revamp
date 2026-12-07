import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { moveRiderShipment } from './rider-state';
test('a late rider update cannot overwrite a newer state or a reassigned rider', async () => {
  const db = new FakeDb(); const old = { id: 's', status: 'BOOKED', riderPhone: '+2348035551234' };
  db.seed('Shipment', { ...old, status: 'CONFIRMED' });
  await assert.rejects(moveRiderShipment(db.client(), old, 'PICKED_UP'), /CHANGED/);
  assert.equal(db.table('Shipment').get('s')!.status, 'CONFIRMED');
  db.seed('Shipment', { ...old, riderPhone: '+2348000000000' });
  await assert.rejects(moveRiderShipment(db.client(), old, 'PICKED_UP'), /CHANGED/);
  db.seed('Shipment', old); await moveRiderShipment(db.client(), old, 'PICKED_UP');
  assert.equal(db.table('Shipment').get('s')!.status, 'PICKED_UP');
});
