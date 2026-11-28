import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { riderWebAction, riderWebPage } from '../functions/shared/rider-web';
import { sha256 } from '../functions/shared/proof-chain';
const token = 'a'.repeat(43);
function seed() {
  const db = new FakeDb();
  db.seed('RiderAccess', { id: sha256(token), shipmentId: 's', phone: '+2348035551234', expiresAt: new Date(Date.now() + 60_000).toISOString() });
  db.seed('Shipment', { id: 's', agreementId: 'a', method: 'RIDER', status: 'BOOKED', riderPhone: '+2348035551234', riderRef: 'ABC123', participants: ['buyer', 'seller'] });
  db.seed('Agreement', { id: 'a', status: 'IN_PROGRESS', activeShipmentId: 's' });
  return db;
}
const apply = async () => 'Recorded';
test('rider link only exposes minimal delivery state and rejects expired/changed assignments', async () => {
  const db = seed();
  assert.deepEqual(await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply), { ref: 'ABC123', status: 'BOOKED', agreementStatus: 'IN_PROGRESS', canAct: true, payment: null });
  db.table('Shipment').get('s')!.riderPhone = '+2348000000000';
  await assert.rejects(riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply), /LINK_EXPIRED/);
});
test('GPS updates require a valid scoped link, valid coordinates and are throttled', async () => {
  const db = seed();
  await assert.rejects(riderWebAction(db.client(), { riderToken: token, action: 'location', lat: 100, lng: 3 }, apply), /INVALID_LOCATION/);
  for (let i = 0; i < 2; i++) await riderWebAction(db.client(), { riderToken: token, action: 'location', lat: 6.5, lng: 3.4, accuracyM: 10 }, apply);
  assert.equal(db.rows('DeliveryEvent').length, 1);
  assert.equal(db.table('Shipment').get('s')!.lastLat, 6.5);
  db.table('Agreement').get('a')!.status = 'DISPUTED';
  await assert.rejects(riderWebAction(db.client(), { riderToken: token, action: 'location', lat: 6, lng: 3 }, apply), /NOT_ACTIVE/);
});
test('rider cannot jump to delivered without pickup and the buyer code', async () => {
  const db = seed();
  await assert.rejects(riderWebAction(db.client(), { riderToken: token, action: 'delivered', code: '123456' }, apply), /INVALID_STEP/);
  db.table('Shipment').get('s')!.status = 'PICKED_UP';
  await assert.rejects(riderWebAction(db.client(), { riderToken: token, action: 'delivered' }, apply), /CODE_REQUIRED/);
});
test('rider page keeps tokens out of query strings and applies a restrictive CSP', () => {
  const page = riderWebPage();
  assert.match(page.headers['Content-Security-Policy'], /frame-ancestors 'none'/);
  assert.match(page.body, /location.hash/);
  assert.match(page.body, /history.replaceState/);
  assert.match(page.body, /clearWatch/);
});

test('rider sees a buyer/admin terminal update but cannot keep changing delivery', async () => {
  const db = seed(); db.table('Shipment').get('s')!.status = 'CONFIRMED';
  const state = await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply);
  assert.equal(state.status, 'CONFIRMED'); assert.equal(state.canAct, false);
  await assert.rejects(riderWebAction(db.client(), { riderToken: token, action: 'pickup' }, apply), /NOT_ACTIVE/);
  assert.match(riderWebPage().body, /setInterval/);
  assert.match(riderWebPage().body, /document.hidden/);
});
