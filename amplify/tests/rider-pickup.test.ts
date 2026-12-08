import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// A rider must know where to go: the seller gives the pickup address when sending the rider (or Cleer uses one it
// already has), the rider page shows it with a map pin, and the seller can add or correct it until pickup.

process.env.RIDER_GATEWAY_URL = 'https://rider.example/';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/delivery-action/handler');
const { riderWebAction, riderWebPage } = await import('../functions/shared/rider-web');
const call = (action: string, payload: any = {}, sub = 'seller') =>
  Promise.resolve(handler({ identity: { sub }, arguments: { agreementId: 'a', action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})).then(r => JSON.parse(r as string));
const apply = async () => 'Recorded';
const page = (link: string) => riderWebAction(db.client(), { riderToken: link.split('#')[1], action: 'get' }, apply, undefined, 'k');

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', firstName: 'Tolu', phoneNumber: '+2348000000001' });
  db.seed('User', { id: 'seller', firstName: 'John', phoneNumber: '+2348000000002' });
  db.seed('Agreement', { id: 'a', shortCode: 'CLR1', amount: 50000, currency: 'NGN', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], status: 'FUNDED', description: 'Refrigerator' });
});

test('the pickup the seller types, with a map pin, is on the job and on the rider page', async () => {
  const r = await call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone: '08035551234', pickup: { name: '12 Allen Avenue, Ikeja', address: '12 Allen Avenue, Ikeja', lat: 6.6, lng: 3.35, phone: 'ignored' } });
  assert.deepEqual(db.rows('Shipment')[0].pickup, { name: '12 Allen Avenue, Ikeja', address: '12 Allen Avenue, Ikeja', lat: 6.6, lng: 3.35 });
  const d: any = await page(r.riderLink);
  assert.equal(d.pickup.name, 'John');
  assert.equal(d.pickup.address, '12 Allen Avenue, Ikeja');
  assert.deepEqual([d.pickup.lat, d.pickup.lng], [6.6, 3.35]);
});

test('with nothing typed, the seller’s own saved pickup is used', async () => {
  db.seed('User', { ...db.table('User').get('seller')!, courierPickup: JSON.stringify({ name: 'Shop', address: '3 Broad Street, Lagos Island', state: 'Lagos' }) });
  await call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone: '08035551234' });
  assert.equal(db.rows('Shipment')[0].pickup.address, '3 Broad Street, Lagos Island');
});

test('the seller adds or corrects the pickup until the parcel is collected', async () => {
  const r = await call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone: '08035551234' });
  assert.equal(db.rows('Shipment')[0].pickup, undefined);
  assert.equal((await page(r.riderLink) as any).pickup.address, null, 'the page then tells the rider to call the seller');
  await assert.rejects(call('setRiderPickup', { pickup: { address: '1 Road' } }, 'buyer'), /FORBIDDEN|NOT_ALLOWED/);
  await call('setRiderPickup', { pickup: { name: 'Balogun Market, gate 2', address: 'Balogun Market, gate 2' } });
  assert.equal((await page(r.riderLink) as any).pickup.address, 'Balogun Market, gate 2');
  db.seed('Shipment', { ...db.rows('Shipment')[0], status: 'PICKED_UP' });
  await assert.rejects(call('setRiderPickup', { pickup: { address: 'Elsewhere 22' } }));
});

test('the page has the "ask the seller" line in every language and maps to the pin when there is one', () => {
  const body = riderWebPage().body;
  assert.equal(body.match(/askWhere:'/g)?.length, 5);
  assert.match(body, /who\.lat\+','\+who\.lng/);
});

test('a seller can’t send a rider with nowhere to deliver: the address is asked for unless Cleer already holds the buyer’s', async () => {
  await assert.rejects(call('assignRider', { name: 'Musa', phone: '08035551234' }), /DROPOFF_REQUIRED/);
  await assert.rejects(call('assignRider', { name: 'Musa', phone: '08035551234', dropoff: { state: 'Lagos' } }), /DROPOFF_REQUIRED/);
  assert.equal(db.rows('Shipment').length, 0);
  // The landmark travels with the address, since a stored place has no field of its own for it.
  const r = await call('assignRider', { name: 'Musa', phone: '08035551234', dropoff: { address: '12 Admiralty Way, Lekki', landmark: 'opposite Mega Chicken', state: 'Lagos' } });
  assert.equal(db.rows('Shipment')[0].dropoff.address, '12 Admiralty Way, Lekki · opposite Mega Chicken');
  assert.equal((await page(r.riderLink) as any).dropArea, 'Lagos');
});

test('with the buyer’s own address held by Cleer, the seller types nothing', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, deliveryDropoff: JSON.stringify({ name: 'Tolu Ade', address: '5 Bode Thomas Street', city: 'Surulere', state: 'Lagos', phone: '+2348098765432' }) });
  const r = await call('assignRider', { name: 'Musa', phone: '08035551234' });
  assert.equal((await page(r.riderLink) as any).dropArea, 'Surulere, Lagos');
});

test('the seller adds or corrects where the rider delivers until it is delivered', async () => {
  const r = await call('assignRider', { name: 'Musa', phone: '08035551234', dropoff: { address: '1 Wrong Street', state: 'Lagos' } });
  await assert.rejects(call('setRiderDropoff', { dropoff: { address: '9 Other Road' } }, 'buyer'), /FORBIDDEN|NOT_ALLOWED/);
  await assert.rejects(call('setRiderDropoff', { dropoff: { state: 'Lagos' } }), /INVALID_ADDRESS/);
  db.seed('Shipment', { ...db.rows('Shipment')[0], status: 'PICKED_UP' });
  await call('setRiderDropoff', { dropoff: { address: '5 Bode Thomas Street, Surulere', landmark: 'blue gate', state: 'Lagos', lat: 6.49, lng: 3.35 } });
  const d: any = await page(r.riderLink);
  assert.deepEqual(d.buyer, { name: 'Tolu', address: '5 Bode Thomas Street, Surulere · blue gate', phone: '+2348000000001', altPhone: null, lat: 6.49, lng: 3.35 });
  db.seed('Shipment', { ...db.rows('Shipment')[0], status: 'DELIVERED' });
  await assert.rejects(call('setRiderDropoff', { dropoff: { address: 'Elsewhere 22' } }));
});
