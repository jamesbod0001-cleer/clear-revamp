import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { hashHandoverCode } from '../functions/shared/proof-chain';

// Riders on basic phones: USSD, SMS and voice keys. The seller's pickup code exists only once the rider link was opened.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
process.env.RIDER_GATEWAY_URL = 'https://rider.example.test/';
const { handler: gateway } = await import('../functions/rider-gateway/handler');
const { handler: delivery } = await import('../functions/delivery-action/handler');

const phone = '+2348035551234';
const inbound = async (fields: Record<string, string>) => {
  const r: any = await gateway({ requestContext: { http: { method: 'POST' }, domainName: 'rider.example.test' }, rawPath: '/', rawQueryString: '', headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams(fields).toString(), isBase64Encoded: false } as any, {} as any, () => {});
  return String(r.body);
};
const ussd = (text: string) => inbound({ sessionId: 'sess', serviceCode: '*347*2536#', phoneNumber: phone, text });
const sms = (text: string) => inbound({ from: phone, text });
const shipment = () => db.table('Shipment').get('s')!;

beforeEach(() => {
  db.tables.clear();
  db.seed('Agreement', { id: 'a', status: 'IN_PROGRESS', activeShipmentId: 's', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], amount: 10000, currency: 'NGN', description: 'Shoes' });
  db.seed('Shipment', { id: 's', agreementId: 'a', method: 'RIDER', status: 'BOOKED', riderPhone: phone, riderRef: 'ABC123', riderName: 'Musa', sellerId: 'seller', buyerId: 'buyer', participants: ['buyer', 'seller'] });
});

test('with no seller code, a basic-phone rider records pickup from the USSD menu without being asked for one', async () => {
  assert.match(await ussd('1'), /^END Pickup recorded/);
  assert.equal(shipment().status, 'PICKED_UP');
});

test('once a seller code exists, USSD asks for it instead of refusing, and the right code records pickup', async () => {
  db.seed('Shipment', { ...shipment(), pickupCodeHash: hashHandoverCode('4821', 'key') });
  assert.equal(await ussd('1'), 'CON Type the seller’s 4-digit pickup code');
  assert.equal(shipment().status, 'BOOKED');
  assert.match(await ussd('1*0000'), /^END That pickup code doesn’t match/);
  assert.match(await ussd('1*4821'), /^END Pickup recorded/);
  assert.equal(shipment().status, 'PICKED_UP');
});

test('an SMS or voice pickup with no code says what to do, and a key press with the code records pickup', async () => {
  db.seed('Shipment', { ...shipment(), pickupCodeHash: hashHandoverCode('4821', 'key') });
  assert.equal(await sms('PICKUP ABC123'), 'Pickup needs the seller’s 4-digit code. Ask the seller for it, then reply PICKUP ABC123 and the code.');
  assert.equal(shipment().status, 'BOOKED');
  assert.match(await inbound({ dtmfDigits: '1', callerNumber: phone }), /Pickup needs the seller’s 4-digit code\. Ask the seller for it and try again\./);
  assert.match(await inbound({ dtmfDigits: '14821#', callerNumber: phone }), /Pickup recorded/);
});

test('a rider is texted in plain words in the seller’s chosen language, and the seller gets the pickup code at once', async () => {
  const sent: string[] = [];
  const log = console.log; console.log = (...args: any[]) => { if (args[0] === '[SMS mock]') sent.push(String(args[2])); };
  db.seed('User', { id: 'seller', firstName: 'Ada', lastName: 'Okafor' });
  try {
    for (const [phoneType, lang] of [['BASIC', 'en'], ['SMART', 'pcm']]) {
      db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'FUNDED', activeShipmentId: null });
      db.table('Shipment').clear();
      await delivery({ identity: { sub: 'seller' }, arguments: { agreementId: 'a', action: 'assignRider', payload: JSON.stringify({ dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone, phoneType, lang }) } } as any, {} as any, () => {});
      assert.ok(db.rows('Shipment')[0].pickupCodeHash, 'the pickup code exists from the start');
    }
  } finally { console.log = log; }
  const [basic, smart] = sent.filter(t => /Cleer (job|work)/.test(t));
  // No USSD code is configured in this deployment, so a basic phone is told the SMS replies, never a made-up code to dial.
  assert.match(basic, /^Cleer job ([A-Z0-9]{6}): pick up a parcel from Ada\. Reply PICKUP \1 and the seller’s code · GATE \1 at the buyer’s gate · DELIVERED \1 and the buyer’s code$/);
  assert.doesNotMatch(basic, /Dial|\*347/);
  assert.doesNotMatch(basic, /<|dial .* or dial/i);
  assert.match(smart, /^Cleer work [A-Z0-9]{6}: collect parcel from Ada\. Open: https:\/\/rider\.example\.test\//);
  assert.equal(db.rows('Activity').filter((x: any) => x.userId === 'seller' && x.heading === 'Rider pickup code').length, 2);
  // A Cleer-paid fee needs a smartphone once: a basic-phone rider is paid directly instead.
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'FUNDED', activeShipmentId: null });
  db.table('Shipment').clear();
  await assert.rejects(Promise.resolve(delivery({ identity: { sub: 'seller' }, arguments: { agreementId: 'a', action: 'assignRider', payload: JSON.stringify({ dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone, phoneType: 'BASIC', feeAmount: 1500, acceptFee: true }) } } as any, {} as any, () => {})), /BASIC_PHONE_PAY_OUTSIDE/);
});

test('at the gate the buyer is alerted; a failed delivery holds the money and goes back unless the buyer calls', async () => {
  db.seed('Shipment', { ...shipment(), status: 'OUT_FOR_DELIVERY' });
  assert.match(await ussd(''), /5\. At the gate/);
  assert.match(await ussd('5'), /^END The buyer has been told and Cleer is calling them/);
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'buyer' && x.heading === 'Your rider is at the gate'));
  assert.equal(await ussd('6'), 'CON Why?\n1. Buyer not picking up\n2. Buyer refused\n3. Wrong address\n4. Problem with item');
  // "Buyer not picking up" only after the wait at the gate (RULES.deliveryReturns.doorWaitMs).
  assert.match(await ussd('6*1'), /^END Wait at the gate a little longer/);
  for (const e of db.rows('DeliveryEvent').filter((x: any) => x.type === 'AT_DOOR')) db.seed('DeliveryEvent', { ...e, occurredAt: new Date(Date.now() - 11 * 60_000).toISOString() });
  assert.match(await ussd('6*1'), /^END Recorded\. Wait up to an hour/);
  assert.equal(shipment().status, 'RETURNING');
  assert.equal(db.table('Agreement').get('a')!.autoReleaseBlocked, true);
  assert.ok(db.rows('ExceptionCase').some((x: any) => x.kind === 'RETURN_REVIEW' && /Buyer not picking up/.test(x.summary)));
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'buyer' && x.heading === 'The rider couldn’t deliver'));
  // The buyer called back: the rider goes again.
  assert.match(await ussd('7'), /^END Back on the way/);
  assert.equal(shipment().status, 'OUT_FOR_DELIVERY');
});

test('a rider with several jobs picks one by its number, and "Other" problems are saved as words', async () => {
  db.seed('Shipment', { ...shipment(), status: 'PICKED_UP' });
  db.seed('Agreement', { id: 'b', status: 'IN_PROGRESS', activeShipmentId: 't', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], amount: 5000, currency: 'NGN' });
  db.seed('Shipment', { id: 't', agreementId: 'b', method: 'RIDER', status: 'PICKED_UP', riderPhone: phone, riderRef: 'XYZ789', sellerId: 'seller', buyerId: 'buyer', participants: ['buyer', 'seller'] });
  assert.match(await ussd(''), /^CON Choose a delivery:\n1\. (ABC123|XYZ789)\n2\./);
  assert.match(await ussd('1'), /^CON Cleer job [A-Z0-9]{6}\n5\. At the gate\n3\. Delivered\n6\. Couldn’t deliver\n2\. On the way\n4\. Problem$/);
  db.table('Shipment').delete('t');
  await ussd('4*4');
  assert.ok(db.rows('DeliveryEvent').some((e: any) => e.type === 'ISSUE' && e.note === 'Other problem'));
});

test('a rider working by SMS is texted where to deliver once pickup is recorded', async () => {
  const sent: string[] = [];
  const log = console.log; console.log = (...args: any[]) => { if (args[0] === '[SMS mock]') sent.push(String(args[2])); };
  db.seed('User', { id: 'buyer', firstName: 'Tolu', phoneNumber: '+2348098765432' });
  db.seed('Shipment', { ...shipment(), orderedById: 'seller', riderPhoneType: 'BASIC', dropoff: { name: '5 Bode Thomas Street, Surulere · blue gate', address: '5 Bode Thomas Street, Surulere · blue gate', state: 'Lagos' } });
  try { assert.match(await sms('PICKUP ABC123'), /Pickup recorded/); } finally { console.log = log; }
  const drop = sent.find(t => /deliver to/.test(t));
  assert.equal(drop, 'Cleer job ABC123: deliver to Tolu, 5 Bode Thomas Street, Surulere · blue gate. Call +2348098765432');
});

test('basic phone, start to finish: 5 straight after pickup counts, the buyer’s code delivers, and 8 with the seller’s code ends a return', async () => {
  // Found by driving the menus: pressing 5 right after pickup used to leave the parcel "picked up" and no gate alert.
  db.seed('Shipment', { ...shipment(), status: 'PICKED_UP', pickupCodeHash: hashHandoverCode('4821', 'key'), handoverCodeHash: hashHandoverCode('604218', 'key') });
  assert.match(await ussd('5'), /^END The buyer has been told and Cleer is calling them/);
  assert.equal(shipment().status, 'OUT_FOR_DELIVERY');
  assert.ok(db.rows('DeliveryEvent').some((e: any) => e.type === 'AT_DOOR'));
  assert.match(await ussd('3'), /^CON Type the buyer’s 6-digit code/);
  assert.match(await ussd('3*604219'), /doesn’t match/);
  assert.notEqual(shipment().status, 'DELIVERED');
  assert.match(await ussd('3*604218'), /^END Delivered/);
  assert.equal(shipment().status, 'DELIVERED');
});

test('a return by text or key press still needs seller confirmation in Cleer', async () => {
  db.seed('Shipment', { ...shipment(), status: 'RETURNING', pickupCodeHash: hashHandoverCode('4821', 'key') });
  assert.match(await ussd(''), /8\. Back with the seller/);
  assert.match(await sms('RETURNED ABC123 4821'), /Ask the seller/);
  assert.equal(shipment().status, 'RETURNING');
  assert.match(await inbound({ dtmfDigits: '84821#', callerNumber: phone }), /Ask the seller/);
  assert.equal(shipment().status, 'RETURNING');
});
