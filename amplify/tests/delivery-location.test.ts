import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { appendDeliveryEvent } from '../functions/shared/proof-chain';

test('only the rider or courier moves the shipment’s last location; a buyer’s or seller’s own position never does', async () => {
  const db = new FakeDb();
  db.seed('Shipment', { id: 's', agreementId: 'a', method: 'RIDER', status: 'BOOKED', participants: ['buyer', 'seller'] });
  const client = db.client(), shipment = () => db.table('Shipment').get('s')!;

  await appendDeliveryEvent(client, shipment(), { type: 'PACKING_PHOTO', source: 'SELLER_APP', actorId: 'seller', lat: 6.61, lng: 3.35 });
  assert.equal(shipment().lastLat ?? null, null, 'the seller’s shop is not the delivery location');
  assert.equal(shipment().lastLocationAt ?? null, null);

  await appendDeliveryEvent(client, shipment(), { type: 'LOCATION', source: 'RIDER_WEB', actorId: 'RIDER:+2348035551234', lat: 6.5, lng: 3.4, occurredAt: '2026-12-01T10:00:00.000Z' });
  assert.deepEqual([shipment().lastLat, shipment().lastLng, shipment().lastLocationAt], [6.5, 3.4, '2026-12-01T10:00:00.000Z']);

  for (const [type, source, actorId] of [['NOT_ARRIVED', 'BUYER_APP', 'buyer'], ['PICKED_UP', 'SELLER_APP', 'seller'], ['BUYER_CONFIRMED', 'BUYER_APP', 'buyer'], ['ADMIN_NOTE', 'ADMIN', 'staff']]) {
    await appendDeliveryEvent(client, shipment(), { type, source, actorId, lat: 9.07, lng: 7.4 });
  }
  assert.deepEqual([shipment().lastLat, shipment().lastLng, shipment().lastLocationAt], [6.5, 3.4, '2026-12-01T10:00:00.000Z'], 'the rider’s last position still stands');

  await appendDeliveryEvent(client, shipment(), { type: 'OUT_FOR_DELIVERY', source: 'COURIER_API', lat: 6.45, lng: 3.39, occurredAt: '2026-12-01T11:00:00.000Z' });
  assert.deepEqual([shipment().lastLat, shipment().lastLng], [6.45, 3.39]);

  // The positions are still kept on the events themselves, as proof, and the chain covers every event.
  const events = db.rows('DeliveryEvent');
  assert.equal(events.length, 7);
  assert.equal(events.find((e: any) => e.type === 'PACKING_PHOTO')?.lat, 6.61);
  assert.equal(shipment().lastEventHash, events[events.length - 1].hash);
});
