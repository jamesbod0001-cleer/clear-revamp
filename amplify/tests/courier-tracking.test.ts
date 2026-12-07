import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { ShipbubbleCourier } from '../functions/shared/providers/shipbubble';
import { applyCourierStatus, syncShipbubbleTracking } from '../functions/shared/courier-status';

const now = '2026-11-22T10:00:00.000Z';
const deliver = { providerRef: 'SB-1234', status: 'DELIVERED' as const, occurredAt: now };

function setup() {
  const db = new FakeDb();
  db.seed('Agreement', { id: 'a', senderId: 'buyer', recipientId: 'seller', status: 'IN_PROGRESS',
    activeShipmentId: 'shipment', deliveryMethod: 'COURIER' });
  const shipment = db.seed('Shipment', { id: 'shipment', status: 'IN_TRANSIT', method: 'COURIER',
    agreementId: 'a', provider: 'shipbubble', providerRef: deliver.providerRef, participants: ['buyer', 'seller'] });
  return { db, client: db.client(), shipment };
}

test('Shipbubble batch tracking uses authenticated lookups and ignores unrequested references', async t => {
  const realFetch = globalThis.fetch;
  t.after(() => { globalThis.fetch = realFetch; });
  globalThis.fetch = (async (url: string, init?: RequestInit) => {
    assert.equal(url, 'https://api.shipbubble.com/v1/shipping/labels/list/SB-1234,SB-5678');
    assert.equal(new Headers(init?.headers).get('Authorization'), 'Bearer test');
    return Response.json({ status: 'success', data: { results: [
      { order_id: 'SB-1234', status: 'completed', package_status: [{ datetime: '2026-11-22 11:00:00' }] },
      { order_id: 'SB-5678', status: 'unknown' },
      { order_id: 'SB-OTHER', status: 'completed' },
    ] } });
  }) as typeof fetch;
  const courier = new ShipbubbleCourier('https://api.shipbubble.com', 'test');
  assert.deepEqual(await courier.trackMany(['SB-1234', 'SB-5678']), [{ ...deliver, note: undefined }]);
});

test('the tracking sweep starts a review once and never treats a courier scan as buyer approval', async () => {
  const { db, client } = setup();
  const courier = { trackMany: async () => [deliver] };
  await Promise.all([syncShipbubbleTracking(client, courier), syncShipbubbleTracking(client, courier)]);
  await syncShipbubbleTracking(client, courier);
  assert.equal(db.rows('Shipment')[0].status, 'DELIVERED');
  assert.equal(db.rows('Agreement')[0].status, 'READY_FOR_RELEASE');
  assert.deepEqual(db.rows('DeliveryEvent').map(e => e.type), ['DELIVERED']);
});

test('carrier cancellations hold funds and do not alter unrelated or manually added deliveries', async () => {
  const { db, client, shipment } = setup();
  const cancelled = { ...deliver, status: 'CANCELLED' as const };
  await applyCourierStatus(client, shipment, 'shipbubble', { ...cancelled, providerRef: 'another-order' });
  assert.equal(db.rows('Agreement')[0].autoReleaseBlocked, undefined);
  db.seed('Shipment', { ...shipment, externalTracking: true });
  await applyCourierStatus(client, shipment, 'shipbubble', cancelled);
  assert.equal(db.rows('Agreement')[0].autoReleaseBlocked, undefined);
  db.seed('Shipment', shipment);
  await applyCourierStatus(client, shipment, 'shipbubble', cancelled);
  assert.equal(db.rows('Agreement')[0].autoReleaseBlocked, true);
  assert.equal(db.rows('Shipment')[0].status, 'CANCELLED');
  assert.equal(db.rows('ExceptionCase').length, 1);
});

test('Shipbubble quotes use parcel dimensions and only advertise naira rates', async t => {
  const realFetch = globalThis.fetch;
  t.after(() => { globalThis.fetch = realFetch; });
  const calls: any[] = [];
  let categoryLookups = 0;
  const savedCategory = process.env.SHIPBUBBLE_CATEGORY_ID;
  t.after(() => { if (savedCategory === undefined) delete process.env.SHIPBUBBLE_CATEGORY_ID; else process.env.SHIPBUBBLE_CATEGORY_ID = savedCategory; });
  delete process.env.SHIPBUBBLE_CATEGORY_ID;
  globalThis.fetch = (async (url: string, init?: RequestInit) => {
    if (url.endsWith('/address/validate')) return Response.json({ data: { address_code: 123 } });
    if (url.endsWith('/labels/categories')) { categoryLookups++; return Response.json({ data: [{ category_id: 7, category: 'Electronics and gadgets' }, { category_id: 9, category: 'Others' }] }); }
    calls.push(JSON.parse(String(init?.body)));
    return Response.json({ data: { request_token: 'req', couriers: [
      { currency: 'NGN', total: 1200, courier_id: 4, courier_name: 'Standard', service_code: 'standard' },
      { currency: 'USD', total: 12, courier_id: 5, courier_name: 'Express', service_code: 'express' },
    ] } });
  }) as typeof fetch;
  const courier = new ShipbubbleCourier('https://api.shipbubble.com', 'test');
  const size = { length: 32, width: 28, height: 10 };
  const rates = await courier.quote({ name: 'Ikeja' }, { name: 'Yaba' }, 2, 15000, size);
  assert.deepEqual(calls[0].package_dimension, size);
  assert.deepEqual(rates.map(r => [r.price, r.quoteId]), [[1200, 'req|standard|4']]);
  // With no category set, Shipbubble's own general category is looked up once and reused.
  assert.equal(calls[0].category_id, 9);
  await courier.quote({ name: 'Ikeja' }, { name: 'Yaba' }, 2, 15000, size);
  assert.equal(categoryLookups, 1);
  // No parcel size given (missing or empty): a typical carton is sent, because Shipbubble refuses a price without one.
  await courier.quote({ name: 'Ikeja' }, { name: 'Yaba' }, 2, 15000, null);
  assert.deepEqual(calls.at(-1).package_dimension, { length: 30, width: 20, height: 15 });
  await courier.quote({ name: 'Ikeja' }, { name: 'Yaba' }, 2, 15000);
  assert.deepEqual(calls.at(-1).package_dimension, { length: 30, width: 20, height: 15 });
  // A category that is set is used as it is, with no lookup.
  process.env.SHIPBUBBLE_CATEGORY_ID = '42';
  await new ShipbubbleCourier('https://api.shipbubble.com', 'test').quote({ name: 'Ikeja' }, { name: 'Yaba' }, 2, 15000, size);
  assert.equal(calls.at(-1).category_id, 42);
  assert.equal(categoryLookups, 1);
});

test('Shipbubble is sent an address that names the state and the country, without repeating what is already there', async () => {
  const { fullAddress } = await import('../functions/shared/providers/shipbubble');
  assert.equal(fullAddress({ name: 'Shop', address: '12 Allen Avenue, Ikeja', state: 'Lagos' }), '12 Allen Avenue, Ikeja, Lagos, Nigeria');
  assert.equal(fullAddress({ name: 'Shop', address: '12 Allen Avenue, Ikeja, Lagos', state: 'Lagos' }), '12 Allen Avenue, Ikeja, Lagos, Nigeria');
  assert.equal(fullAddress({ name: 'Shop', address: '5 Bode Thomas Street, Surulere, Lagos, Nigeria', state: 'Lagos' }), '5 Bode Thomas Street, Surulere, Lagos, Nigeria');
  assert.equal(fullAddress({ name: 'Wuse Market', state: 'FCT Abuja' }), 'Wuse Market, FCT Abuja, Nigeria');
  assert.equal(fullAddress({ name: 'Shop', address: '3 Lagos Street, Kano,', state: 'Kano' }), '3 Lagos Street, Kano, Nigeria');
});

test('Shipbubble is given a person-style name: a shop name or an address typed as the name falls back', async () => {
  const { personName } = await import('../functions/shared/providers/shipbubble');
  assert.equal(personName('Ada Obi', 'Cleer buyer'), 'Ada Obi');
  assert.equal(personName('13 King Haggai, Berger', 'Cleer seller'), 'King Haggai Berger');
  assert.equal(personName('Shop 24', 'Cleer seller'), 'Cleer seller');
  assert.equal(personName('', 'Cleer buyer'), 'Cleer buyer');
  assert.equal(personName(undefined, 'Cleer buyer'), 'Cleer buyer');
});
