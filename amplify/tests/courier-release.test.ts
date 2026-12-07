import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { applyCourierStatus, syncTrackedShipments, COURIER_RECORD_MIN_WINDOW_MS } from '../functions/shared/courier-status';
import { runAutoRelease, reviewCourierHolds } from '../functions/evaluate-deadlines/auto-release';
import type { CourierUpdate } from '../functions/shared/providers/courier-provider';

const hour = 3_600_000;
const ago = (ms: number) => new Date(Date.now() - ms).toISOString();
const delivered: CourierUpdate = { providerRef: 'FZ1', status: 'DELIVERED', occurredAt: ago(30 * hour) };

/** A deal whose Fez delivery was recorded by the courier, and whose buyer has said nothing. */
function setup(over: { shipment?: any; agreement?: any } = {}) {
  const db = new FakeDb();
  db.seed('User', { id: 'seller', level: 'BRONZE' });
  db.seed('Agreement', { id: 'a', senderId: 'buyer', recipientId: 'seller', status: 'READY_FOR_RELEASE', activeShipmentId: 's',
    releaseEligibleAt: ago(hour), inspectionWindowSec: 86_400, ...over.agreement });
  db.seed('Shipment', { id: 's', agreementId: 'a', method: 'COURIER', kind: 'COURIER_BOOKED', provider: 'fez', providerRef: 'FZ1', quotedPrice: 2000,
    status: 'DELIVERED', deliveredAt: ago(30 * hour), participants: ['buyer', 'seller'], ...over.shipment });
  db.seed('DeliveryEvent', { id: 'e1', shipmentId: 's', agreementId: 'a', type: 'DELIVERED', source: 'COURIER_API', occurredAt: ago(30 * hour), hash: 'h' });
  return { db, client: db.client() };
}
const courierSays = (u: CourierUpdate | null) => async () => u;
const courierDown = async (): Promise<CourierUpdate | null> => { throw new Error('timeout'); };
const agreement = (db: FakeDb) => db.table('Agreement').get('a')!;

test('a silent buyer: the courier’s delivered record releases the money once the check time ends', async () => {
  const { db, client } = setup();
  await runAutoRelease(client, courierSays(delivered));
  assert.equal(agreement(db).status, 'PROCESSING_RELEASE');
  assert.ok(db.rows('Activity').some(r => r.userId === 'seller' && r.heading === 'Payment released'));
});

test('the courier is asked again at release time: a failure it reported since stops the release and holds the money', async () => {
  const { db, client } = setup();
  await runAutoRelease(client, courierSays({ ...delivered, status: 'FAILED', occurredAt: ago(0) }));
  assert.equal(agreement(db).status, 'READY_FOR_RELEASE');
  assert.equal(agreement(db).autoReleaseBlocked, true);
  assert.equal(agreement(db).autoReleaseBlockReason, 'COURIER_FAILED');
  assert.equal(db.table('Shipment').get('s')!.status, 'FAILED');
});

test('a courier that cannot be reached delays the release, then asks staff; it never releases blind', async () => {
  const { db, client } = setup();
  await runAutoRelease(client, courierDown);
  assert.equal(agreement(db).status, 'READY_FOR_RELEASE');
  assert.notEqual(agreement(db).autoReleaseBlocked, true, 'retried on the next run');
  db.seed('Agreement', { ...agreement(db), releaseEligibleAt: ago(80 * hour) });
  await runAutoRelease(client, courierSays(null));
  assert.equal(agreement(db).autoReleaseBlockReason, 'COURIER_UNREACHABLE');
  assert.equal(agreement(db).status, 'READY_FOR_RELEASE');
});

test('a "delivered" the courier later took back does not count, even if the courier now says delivered again', async () => {
  const { db, client } = setup();
  db.seed('DeliveryEvent', { id: 'e2', shipmentId: 's', agreementId: 'a', type: 'FAILED', source: 'COURIER_API', occurredAt: ago(2 * hour), hash: 'h2' });
  await runAutoRelease(client, courierSays(delivered));
  assert.equal(agreement(db).status, 'READY_FOR_RELEASE');
  assert.equal(agreement(db).autoReleaseBlockReason, 'SILENT_BUYER_WEAK_PROOF');
});

test('the practice courier and the seller’s own courier never count as courier proof', async () => {
  for (const shipment of [
    { kind: 'COURIER_PRACTICE', provider: 'mock', providerRef: 'MOCK1' },
    { kind: undefined, provider: 'fez', providerRef: undefined, externalTracking: true, waybillNumber: 'W1', status: 'IN_TRANSIT' },
  ]) {
    const { db, client } = setup({ shipment });
    await runAutoRelease(client, courierSays({ ...delivered, providerRef: 'MOCK1' }));
    assert.equal(agreement(db).status, 'READY_FOR_RELEASE', JSON.stringify(shipment));
    assert.equal(agreement(db).autoReleaseBlockReason, 'SILENT_BUYER_WEAK_PROOF');
  }
});

test('a failed or returned report after a "delivered" scan holds the money and tells both sides', async () => {
  const { db, client } = setup({ agreement: { releaseEligibleAt: new Date(Date.now() + 10 * hour).toISOString() } });
  await applyCourierStatus(client, db.table('Shipment').get('s')!, 'fez', { ...delivered, status: 'FAILED', occurredAt: ago(0) });
  assert.equal(db.table('Shipment').get('s')!.status, 'FAILED');
  assert.equal(agreement(db).autoReleaseBlockReason, 'COURIER_FAILED');
  assert.deepEqual(db.rows('Activity').filter(r => r.heading === 'Delivery failed').map(r => r.userId).sort(), ['buyer', 'seller']);
});

test('a courier "delivered" gives the buyer at least the minimum check time, even from a Gold seller', async () => {
  const { db, client } = setup({ shipment: { status: 'OUT_FOR_DELIVERY', deliveredAt: undefined }, agreement: { status: 'IN_PROGRESS', releaseEligibleAt: undefined } });
  db.seed('User', { id: 'seller', level: 'GOLD' });
  await applyCourierStatus(client, db.table('Shipment').get('s')!, 'fez', { ...delivered, occurredAt: ago(0) });
  const a = agreement(db);
  assert.equal(a.status, 'READY_FOR_RELEASE');
  assert.ok(Date.parse(a.releaseEligibleAt) - Date.now() >= COURIER_RECORD_MIN_WINDOW_MS - 60_000);
  assert.ok(db.rows('Activity').some(r => r.userId === 'seller' && r.heading === 'Courier delivered the item'));
});

test('deals held under the old rule get a fresh full check time, never an instant release', async () => {
  const { db, client } = setup({ agreement: { autoReleaseBlocked: true, autoReleaseBlockReason: 'SILENT_BUYER_WEAK_PROOF', releaseEligibleAt: ago(48 * hour) } });
  await reviewCourierHolds(client, courierSays(delivered));
  const a = agreement(db);
  assert.equal(a.autoReleaseBlocked, false);
  assert.ok(Date.parse(a.releaseEligibleAt) - Date.now() > 23 * hour);
  await runAutoRelease(client, courierSays(delivered));
  assert.equal(agreement(db).status, 'READY_FOR_RELEASE', 'not released before the new check time ends');
  assert.ok(db.rows('Activity').some(r => r.userId === 'buyer' && r.heading === 'Did you get your item?'));
});

test('staff approval is honoured for that delivery, so the release does not loop back into the same hold', async () => {
  const { db, client } = setup({ shipment: { kind: 'BUS', method: 'BUS', provider: undefined, providerRef: undefined, status: 'AT_PARK' },
    agreement: { releaseApprovedFor: 's' } });
  await runAutoRelease(client, courierSays(null));
  assert.equal(agreement(db).status, 'PROCESSING_RELEASE');
  // An approval for an earlier delivery does not carry over.
  const other = setup({ shipment: { kind: 'BUS', method: 'BUS', provider: undefined, providerRef: undefined, status: 'AT_PARK' }, agreement: { releaseApprovedFor: 'old' } });
  await runAutoRelease(other.client, courierSays(null));
  assert.equal(agreement(other.db).status, 'READY_FOR_RELEASE');
});

test('courier polling follows delivered parcels until release, and asks about the longest-waiting first', async () => {
  const db = new FakeDb(), client = db.client();
  const asked: string[] = [];
  for (const [id, status, deliveredAt, lastPolledAt] of [['recent', 'DELIVERED', ago(2 * hour), ago(hour)], ['old', 'DELIVERED', ago(20 * 24 * hour), undefined],
    ['moving', 'IN_TRANSIT', undefined, ago(3 * hour)], ['never', 'BOOKED', undefined, undefined]] as const) {
    db.seed('Shipment', { id, agreementId: `a-${id}`, method: 'COURIER', kind: 'COURIER_BOOKED', provider: 'fez', providerRef: `R-${id}`, status, deliveredAt, lastPolledAt, createdAt: ago(30 * 24 * hour) });
  }
  await syncTrackedShipments(client, 'fez', { track: async (ref: string) => { asked.push(ref); return null; } });
  assert.deepEqual(asked, ['R-never', 'R-moving', 'R-recent'], 'delivered parcels past the follow-up time are left alone');
  assert.ok(db.table('Shipment').get('never')!.lastPolledAt);
});
