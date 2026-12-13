import assert from 'node:assert/strict';
import test from 'node:test';
import { courierQuietSince } from './delivery-watch';

const shipment = { kind: 'COURIER_BOOKED', status: 'IN_TRANSIT' };
const events = [
  { type: 'PICKED_UP', occurredAt: '2026-12-07T09:00:00Z' },
  { type: 'IN_TRANSIT', occurredAt: '2026-12-08T11:00:00Z' },
  { type: 'LOCATION', occurredAt: '2026-12-10T08:00:00Z' },
];

test('both sides learn when a quiet courier last moved the parcel, once the daily watch flagged it', () => {
  assert.equal(courierQuietSince({ remindersSent: ['COURIER_QUIET'] }, shipment, events), '2026-12-08T11:00:00.000Z', 'a location ping is not the courier moving it');
  assert.equal(courierQuietSince({ remindersSent: [] }, shipment, events), null, 'not flagged yet');
  assert.equal(courierQuietSince({ remindersSent: ['COURIER_QUIET'] }, { ...shipment, status: 'DELIVERED' }, events), null, 'it moved on since');
  assert.equal(courierQuietSince({ remindersSent: ['COURIER_QUIET'] }, { kind: 'RIDER', status: 'IN_TRANSIT' }, events), null);
  assert.equal(courierQuietSince({ remindersSent: ['COURIER_QUIET'] }, shipment, []), null);
});
