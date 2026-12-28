import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { hashPin } from '../functions/shared/pin';

// Delivery fixes from the owner's tap-through: the seller's own courier gets the buyer's address before the waybill,
// the rider pickup code is on the seller's screen, the delivery code stays the same until it expires, a booking under
// review blocks everything, "I received it" answers the holds the buyer caused, bus phone rules, and one cancel request.

process.env.RIDER_GATEWAY_URL = 'https://rider.example/';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/delivery-action/handler');
const { sealAddress } = await import('../functions/shared/courier-quote');
const { handoverCodeMatches } = await import('../functions/shared/proof-chain');
const call = (action: string, payload: any = {}, sub = 'seller') =>
  Promise.resolve(handler({ identity: { sub }, arguments: { agreementId: 'a', action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})).then(r => JSON.parse(r as string));
const deal = () => db.table('Agreement').get('a')!;
const KEY = 'key'; // the test HANDOVER_CODE_KEY
const home = { name: 'Chioma Obi', address: '4 Admiralty Way, Lekki', state: 'Lagos', phone: '+2348031112222' };
const soon = () => new Date(Date.now() + 2 * 3600_000).toISOString();
const silently = async <T>(f: () => Promise<T>) => { const log = console.log; console.log = () => {}; try { return await f(); } finally { console.log = log; } };

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', identityId: 'buyer-storage', phoneNumber: '+2348000000001', isPhoneVerified: true });
  db.seed('UserPin', { id: 'buyer', hash: hashPin('482913', ''), attempts: 0 });
  db.seed('User', { id: 'seller', identityId: 'seller-storage', phoneNumber: '+2348000000002', firstName: 'Ada' });
  db.seed('Agreement', { id: 'a', shortCode: 'CLR1', amount: 25000, currency: 'NGN', category: 'physical_goods', disbursementType: 'ONE_TIME', senderId: 'buyer', recipientId: 'seller',
    participants: ['buyer', 'seller'], status: 'FUNDED', description: 'Wig', deliveryDropoff: sealAddress(KEY, home as any), deliveryDropoffArea: 'Lagos' });
});

test('a seller sending it with their own courier sees the buyer’s address and phone before the waybill; never with a Cleer courier', async () => {
  // Nothing chosen yet: the screen alone does not show it.
  const before = await call('get');
  assert.equal(before.buyerAddress, null);
  assert.equal(before.addressHeld, true, 'the forms know Cleer holds the address, even for shop staff');
  assert.ok(before.actions.includes('ownCourierAddress'));
  // "Booked already" asks for it.
  const { buyerAddress } = await call('ownCourierAddress');
  assert.deepEqual([buyerAddress.address, buyerAddress.state, buyerAddress.phone, buyerAddress.name], [home.address, home.state, home.phone, home.name]);
  // The buyer never asks for it this way.
  await assert.rejects(call('ownCourierAddress', {}, 'buyer'), /FORBIDDEN/);
  // Once the waybill is added it stays on the seller's delivery screen.
  await silently(() => call('attachDomesticTracking', { carrier: 'GIG', trackingNumber: 'GIG-12345' }));
  assert.equal((await call('get')).buyerAddress.address, home.address);
  assert.equal((await call('get', {}, 'buyer')).buyerAddress, null);
});

test('while a Cleer courier is booked the address stays hidden and cannot be asked for', async () => {
  db.seed('Shipment', { id: 'c1', agreementId: 'a', method: 'COURIER', kind: 'COURIER_BOOKED', provider: 'fez', providerRef: 'FZ1', status: 'BOOKED', createdAt: new Date().toISOString(), participants: ['buyer', 'seller'] });
  db.seed('Agreement', { ...deal(), status: 'IN_PROGRESS', activeShipmentId: 'c1', deliveryFeeState: 'BOOKED' });
  const got = await call('get');
  assert.equal(got.buyerAddress, null);
  assert.ok(!got.actions.includes('ownCourierAddress'));
  await assert.rejects(call('ownCourierAddress'), /SHIPMENT_EXISTS/);
});

test('the rider pickup code is on the seller’s delivery screen until pickup, never the buyer’s, and never in a notice', async () => {
  await silently(() => call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone: '08031234567', phoneType: 'SMART', pickup: { address: '12 Allen Avenue, Ikeja' } }));
  const s = db.rows('Shipment')[0];
  const seller = await call('get');
  assert.match(seller.pickupCode, /^\d{4}$/);
  assert.ok(handoverCodeMatches(seller.pickupCode, s.pickupCodeHash, KEY), 'the code shown is the one the rider is checked against');
  assert.equal((await call('get')).pickupCode, seller.pickupCode, 'the same code every time');
  const buyer = await call('get', {}, 'buyer');
  assert.equal(buyer.pickupCode ?? null, null);
  assert.doesNotMatch(JSON.stringify(buyer), new RegExp(seller.pickupCode === '0000' ? 'zzzz' : `"${seller.pickupCode}"`));
  assert.equal(JSON.stringify(seller.shipment).includes('pickupCodeHash'), false, 'never the hash');
  const notice = db.rows('Activity').find((x: any) => x.heading === 'Rider pickup code')!;
  assert.equal(notice.userId, 'seller');
  assert.doesNotMatch(notice.text ?? notice.message ?? JSON.stringify(notice), new RegExp(seller.pickupCode));
  // Picked up: the code is no longer shown.
  db.seed('Shipment', { ...db.table('Shipment').get(s.id)!, status: 'PICKED_UP' });
  assert.equal((await call('get')).pickupCode, null);
});

test('a rider job from before codes were kept gets a new code the seller can see, replacing the old one', async () => {
  db.seed('Shipment', { id: 'r1', agreementId: 'a', sellerId: 'seller', buyerId: 'buyer', method: 'RIDER', kind: 'RIDER', status: 'BOOKED', riderPhone: '+2348031234567', orderedById: 'seller', pickupCodeHash: 'h1:old', createdAt: new Date().toISOString(), participants: ['buyer', 'seller'] });
  db.seed('Agreement', { ...deal(), status: 'IN_PROGRESS', activeShipmentId: 'r1' });
  const { pickupCode } = await call('get');
  assert.match(pickupCode, /^\d{4}$/);
  assert.ok(handoverCodeMatches(pickupCode, db.table('Shipment').get('r1')!.pickupCodeHash, KEY));
});

test('“Text me my code” sends the code on screen; the card shows the same code until it expires, then a new one', async () => {
  await silently(() => call('setMeetup', { place: { name: 'Ikeja City Mall' }, at: soon() }, 'buyer'));
  const shown = await call('resendCode', {}, 'buyer');
  const sent: string[] = [];
  const log = console.log; console.log = (...args: any[]) => { if (args[0] === '[SMS mock]') sent.push(String(args[2])); };
  let texted;
  try { texted = await call('resendCode', { sms: true }, 'buyer'); } finally { console.log = log; }
  assert.equal(texted.handoverCode, shown.handoverCode, 'texting does not make a new code');
  assert.ok(sent.some(t => t.includes(shown.handoverCode)));
  assert.equal((await call('resendCode', {}, 'buyer')).handoverCode, shown.handoverCode, 'the card refreshes to the same code');
  // The code the seller types is still the one on screen.
  await call('meetupChecklist', { items: ['Matches'] }, 'buyer');
  // Expired: the next look gives a fresh one, and only that one works.
  const s = db.rows('Shipment')[0];
  db.seed('HandoverCode', { ...db.table('HandoverCode').get(s.id)!, expiresAt: new Date(Date.now() - 1000).toISOString() });
  const fresh = await call('resendCode', {}, 'buyer');
  assert.notEqual(fresh.handoverCode, undefined);
  assert.ok(Date.parse(fresh.expiresAt) > Date.now());
  await assert.rejects(call('confirmCode', { code: fresh.handoverCode === '000000' ? '111111' : '000000' }), /WRONG_CODE/);
  await call('confirmCode', { code: fresh.handoverCode });
  assert.equal(db.rows('Shipment')[0].status, 'DELIVERED');
});

test('a courier booking under review: both sides are told, and nothing can be booked or set up meanwhile', async () => {
  db.seed('Agreement', { ...deal(), activeShipmentId: 'reserved-1' });
  const seller = await call('get');
  const buyer = await call('get', {}, 'buyer');
  assert.equal(seller.bookingPending, true);
  assert.equal(buyer.bookingPending, true);
  assert.deepEqual(buyer.actions, [], 'no “Set up meetup” while it is checked');
  assert.deepEqual(seller.actions, []);
  await assert.rejects(call('setMeetup', { place: { name: 'Mall' }, at: soon() }, 'buyer'), /BOOKING_PENDING/);
});

test('“I received it” lifts a hold from the buyer’s own report, but a seller’s report or a dispute keeps the money for a check', async () => {
  const run = async (reporter: string | null, reason?: string) => {
    db.tables.delete('Shipment'); db.tables.delete('DeliveryEvent'); db.tables.delete('Activity');
    db.seed('Shipment', { id: 'w1', agreementId: 'a', sellerId: 'seller', buyerId: 'buyer', method: 'COURIER', kind: 'OWN_WAYBILL', externalTracking: true, provider: 'GIG', waybillNumber: 'GIG1', status: 'IN_TRANSIT', createdAt: new Date().toISOString(), participants: ['buyer', 'seller'] });
    db.seed('Agreement', { ...deal(), status: 'IN_PROGRESS', activeShipmentId: 'w1', autoReleaseBlocked: false, autoReleaseBlockReason: null });
    if (reporter) await call('reportIssue', { note: 'Box was wet' }, reporter);
    if (reason) db.seed('Agreement', { ...deal(), autoReleaseBlocked: true, autoReleaseBlockReason: reason });
    const r = await call('buyerConfirm', { pin: '482913' }, 'buyer');
    const told = db.rows('Activity').find((x: any) => x.userId === 'seller' && x.heading === 'Buyer confirmed delivery');
    return { held: r.held, blocked: deal().autoReleaseBlocked, told: JSON.stringify(told) };
  };
  const own = await run('buyer');
  assert.deepEqual([own.held, own.blocked], [false, false]);
  assert.match(own.told, /on its way/);
  const sellers = await run('seller');
  assert.deepEqual([sellers.held, sellers.blocked], [true, true]);
  assert.match(sellers.told, /quick check/);
  const disputed = await run(null, 'DISPUTE:d1');
  assert.deepEqual([disputed.held, disputed.blocked], [true, true]);
  const failedThenDelivered = await run(null, 'DELIVERY_FAILED');
  assert.deepEqual([failedThenDelivered.held, failedThenDelivered.blocked], [false, false]);
  const risk = await run(null, 'RISK_REVIEW');
  assert.equal(risk.held, true);
});

test('a bus the app doesn’t list needs the driver’s phone, not a park agent’s; a listed company needs the agent', async () => {
  const base = { originPark: 'Jibowu', destinationPark: 'Utako', waybillNumber: 'WB1', waybillPhotoKey: 'deliveries/seller-storage/w.jpg', packingPhotoKeys: ['deliveries/seller-storage/p.jpg'] };
  await assert.rejects(call('registerBus', { ...base, busCompany: 'GUO' }), /AGENT_PHONE_REQUIRED/);
  await assert.rejects(call('registerBus', { ...base, busCompany: 'Uncle Sola’s bus' }), /DRIVER_PHONE_REQUIRED/);
  await silently(() => call('registerBus', { ...base, busCompany: 'Uncle Sola’s bus', driverPhone: '08031234567' }));
  assert.equal(db.rows('Shipment')[0].status, 'IN_TRANSIT');
});

test('“Ask Cleer to cancel” the courier makes one staff case and one notice however often it is tapped', async () => {
  db.seed('Shipment', { id: 'c1', agreementId: 'a', method: 'COURIER', kind: 'COURIER_BOOKED', provider: 'fez', providerRef: 'FZ1', status: 'BOOKED', createdAt: new Date().toISOString(), participants: ['buyer', 'seller'] });
  db.seed('Agreement', { ...deal(), status: 'IN_PROGRESS', activeShipmentId: 'c1' });
  assert.ok((await call('get')).actions.includes('askCancelCourier'));
  await call('askCancelCourier');
  const again = await call('askCancelCourier');
  assert.equal(again.alreadyAsked, true);
  assert.equal(db.rows('ExceptionCase').length, 1);
  assert.equal(db.rows('Activity').filter((x: any) => x.heading === 'The seller asked to change the courier').length, 1);
  const got = await call('get');
  assert.equal(got.cancelRequested, true);
  assert.ok(!got.actions.includes('askCancelCourier'), 'the app shows “Request sent” instead of the button');
});

test('the buyer can cancel a meetup they set up', async () => {
  await silently(() => call('setMeetup', { place: { name: 'Ikeja City Mall' }, at: soon() }, 'buyer'));
  assert.ok((await call('get', {}, 'buyer')).actions.includes('cancel'));
  await call('cancel', { reason: 'Buyer cancelled the meetup' }, 'buyer');
  assert.equal(db.rows('Shipment')[0].status, 'CANCELLED');
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'seller' && x.heading === 'Delivery cancelled'));
});
