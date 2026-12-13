import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// Meetups, bus parcels and couriers after the walk-throughs: the code only after checking, no-shows and leaving safely,
// and the daily watch for deliveries that stall without anyone noticing.

process.env.RIDER_GATEWAY_URL = 'https://rider.example/';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/delivery-action/handler');
const { watchDeliveries } = await import('../functions/shared/delivery-watch');
const call = (action: string, payload: any = {}, sub = 'buyer') =>
  Promise.resolve(handler({ identity: { sub }, arguments: { agreementId: 'a', action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})).then(r => JSON.parse(r as string));
const soon = () => new Date(Date.now() + 2 * 3600_000).toISOString();

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', identityId: 'buyer-storage', phoneNumber: '+2348000000001', isPhoneVerified: true });
  db.seed('User', { id: 'seller', identityId: 'seller-storage', phoneNumber: '+2348000000002' });
  db.seed('Agreement', { id: 'a', shortCode: 'CLR1', amount: 2500, currency: 'NGN', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], status: 'FUNDED', description: 'Wig' });
});

test('a meetup code is not texted when it is set up; the buyer can ask for a text after checking', async () => {
  const sent: string[] = [];
  const log = console.log; console.log = (...args: any[]) => { if (args[0] === '[SMS mock]') sent.push(String(args[2])); };
  try {
    // "Use my location" from home is not saved as the venue unless the buyer says they are there.
    await call('setMeetup', { place: { name: 'Ikeja City Mall', lat: 6.6, lng: 3.35 }, at: soon() });
    assert.equal(sent.filter(t => /delivery code/.test(t)).length, 0);
    assert.ok(db.rows('Activity').some((x: any) => x.userId === 'buyer' && x.heading === 'Your delivery code is ready'), 'told in the app instead');
    assert.equal(db.rows('Shipment')[0].meetupPlace.lat ?? null, null);
    const { handoverCode } = await call('resendCode', { sms: true });
    assert.equal(sent.filter(t => t.includes(handoverCode)).length, 1);
  } finally { console.log = log; }
});

test('the seller can suggest another time or place; a no-show is recorded only after the wait; leaving is safe', async () => {
  await call('setMeetup', { place: { name: 'Ikeja City Mall' }, at: soon(), waitMinutes: 15 });
  await call('proposeMeetupChange', { placeName: 'Computer Village gate' }, 'seller');
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'buyer' && x.heading === 'The seller suggested a change'));
  await assert.rejects(call('meetupNoShow', {}, 'seller'), /TOO_EARLY/);
  const s = db.rows('Shipment')[0];
  db.seed('Shipment', { ...s, meetupAt: new Date(Date.now() - 20 * 60_000).toISOString() });
  await call('meetupNoShow', {}, 'seller');
  assert.ok(db.rows('DeliveryEvent').some((e: any) => e.type === 'NO_SHOW'));
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'buyer' && x.heading === 'They waited for you'));
  await call('meetupLeave', { reason: 'It got dark and the place was empty' }, 'buyer');
  assert.equal(db.rows('Shipment')[0].status, 'CANCELLED');
  assert.equal(db.table('Agreement').get('a')!.activeShipmentId ?? null, null, 'money stays held, another way can be chosen');
  assert.ok(db.rows('ExceptionCase').some((x: any) => /felt unsafe/.test(x.summary)));
});

test('the daily watch flags a late bus, a silent buyer at the park and a courier that never collected, once each', async () => {
  const day = 24 * 3600_000, now = Date.now();
  db.seed('Shipment', { id: 'b', agreementId: 'a', method: 'BUS', status: 'IN_TRANSIT', busCompany: 'GUO', destinationPark: 'Jibowu', waybillNumber: 'WB1', busAgentPhone: '+2348031234567', busExpectedAt: new Date(now - 4 * day).toISOString(), participants: ['buyer', 'seller'] });
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'IN_PROGRESS', activeShipmentId: 'b' });
  await watchDeliveries(db.client(), [db.table('Agreement').get('a')], now);
  await watchDeliveries(db.client(), [db.table('Agreement').get('a')], now);
  assert.equal(db.rows('Activity').filter((x: any) => x.heading === 'Has your parcel arrived?').length, 1);
  assert.equal(db.rows('ExceptionCase').filter((x: any) => x.kind === 'SILENT_BUYER').length, 1);
  db.seed('Shipment', { id: 'c', agreementId: 'a', method: 'COURIER', provider: 'fez', providerRef: 'FZ1', status: 'BOOKED', createdAt: new Date(now - 2 * day).toISOString(), participants: ['buyer', 'seller'] });
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, activeShipmentId: 'c' });
  await watchDeliveries(db.client(), [db.table('Agreement').get('a')], now);
  assert.equal(db.rows('ExceptionCase').filter((x: any) => x.kind === 'DELIVERY_BOOKING').length, 1);
});

test('the buyer can decline an extra courier cost, and the seller is told', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, deliveryFee: 2000, deliveryFeeState: 'QUOTED', amount: 4500, deliveryTopUpAgreementId: 't' });
  db.seed('Agreement', { id: 't', serviceKind: 'DELIVERY_TOPUP', deliveryParentAgreementId: 'a', status: 'AWAITING_FUNDING', amount: 600, currency: 'NGN', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'] });
  await call('declineTopUp', {});
  assert.notEqual(db.table('Agreement').get('t')!.status, 'AWAITING_FUNDING');
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'seller' && x.heading === 'The buyer declined the extra cost'));
});

test('Edge-Del-Lost: a quiet courier is chased, then after its 72 hours the parcel is declared lost for staff, once', async () => {
  const H = 3600_000, now = Date.now();
  const lastScan = now - 49 * H;
  db.seed('Shipment', { id: 'q', agreementId: 'a', method: 'COURIER', provider: 'fez', providerRef: 'FZ2', status: 'IN_TRANSIT', createdAt: new Date(now - 80 * H).toISOString(), participants: ['buyer', 'seller'] });
  db.seed('DeliveryEvent', { id: 'e1', shipmentId: 'q', type: 'IN_TRANSIT', occurredAt: new Date(lastScan).toISOString() });
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'IN_PROGRESS', activeShipmentId: 'q' });
  await watchDeliveries(db.client(), [db.table('Agreement').get('a')], now);
  assert.equal(db.rows('ExceptionCase').filter((x: any) => x.kind === 'COURIER_LOST').length, 1, 'chased');
  assert.ok(!db.rows('Activity').some((x: any) => /couldn’t find/.test(x.heading)), 'not lost yet');
  // 72 hours after it went quiet, still no scan.
  const later = lastScan + 48 * H + 72 * H + H;
  await watchDeliveries(db.client(), [db.table('Agreement').get('a')], later);
  await watchDeliveries(db.client(), [db.table('Agreement').get('a')], later);
  const lost = db.rows('ExceptionCase').filter((x: any) => x.kind === 'COURIER_LOST' && x.severity === 'HIGH');
  assert.equal(lost.length, 1);
  assert.match(lost[0].suggestedAction, /Parcel lost by the courier/);
  assert.equal(db.rows('Activity').filter((x: any) => x.heading === 'The courier couldn’t find your parcel' && x.userId === 'buyer').length, 1);
  assert.equal(db.rows('Activity').filter((x: any) => x.heading === 'The courier couldn’t find the parcel' && x.userId === 'seller').length, 1);
  assert.equal(db.table('Agreement').get('a')!.status, 'IN_PROGRESS', 'no money moves until staff decide');
});
