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
  assert.equal(await sms('PICKUP ABC123'), 'Pickup needs the seller’s 4-digit code. Ask the seller for it, then text PICKUP ABC123 and the code.');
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
  // No USSD code and no reply short code in this deployment: a basic phone gets the link, never a code to dial or a
  // reply that can't arrive (a text from the "Cleer" name can't be answered).
  assert.match(basic, /^Cleer job [A-Z0-9]{6}: pick up a parcel from Ada\. Open: https:\/\/rider\.example\.test\//);
  assert.doesNotMatch(basic, /Reply|PICKUP/);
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

test('texts on Termii, calls, USSD and SMS replies on Africa’s Talking: the buyer hears why Cleer called', async () => {
  const buyerPhone = '+2348030000777';
  db.seed('User', { id: 'buyer', firstName: 'Tunde', phoneNumber: buyerPhone, isPhoneVerified: true });
  db.seed('Shipment', { ...shipment(), status: 'OUT_FOR_DELIVERY' });
  const keep = { ...process.env }, realFetch = globalThis.fetch;
  Object.assign(process.env, { MESSAGING_PROVIDER: 'termii', TERMII_SMS_ENABLED: 'true', TERMII_SMS_BASE_URL: 'https://v4.api.termii.com',
    TERMII_API_KEY: 'termii-key', MESSAGING_VOICE_PROVIDER: 'africastalking', MESSAGING_USERNAME: 'cleer', MESSAGING_API_KEY: 'at-key',
    MESSAGING_VOICE_NUMBER: '+2347000000001', MESSAGING_INBOUND_SECRET: 's3cret', SMS_REPLY_TO: '20345 CLEER' });
  const posts: { url: string; body: string }[] = [];
  globalThis.fetch = (async (url: any, o: any) => {
    posts.push({ url: String(url), body: String(o?.body) });
    return String(url).includes('voice.africastalking.com')
      ? Response.json({ entries: [{ phoneNumber: buyerPhone, status: 'Queued', sessionId: 'ATVId_1' }], errorMessage: 'None' })
      : Response.json({ code: 'ok', message_id: '1' });
  }) as typeof fetch;
  const at = async (fields: Record<string, string>, secret = 's3cret') => {
    const r: any = await gateway({ requestContext: { http: { method: 'POST' }, domainName: 'rider.example.test' }, rawPath: '/', rawQueryString: `secret=${secret}`,
      queryStringParameters: { secret }, headers: { 'content-type': 'application/x-www-form-urlencoded' }, body: new URLSearchParams(fields).toString(), isBase64Encoded: false } as any, {} as any, () => {});
    return { status: r.statusCode, body: String(r.body) };
  };
  try {
    assert.equal((await at({ from: phone, text: 'CLEER GATE ABC123' }, 'wrong')).status, 401, 'a callback without Cleer’s secret is refused');
    // The rider texts the short code with Cleer’s keyword first.
    assert.match((await at({ from: phone, to: '20345', text: 'cleer gate abc123' })).body, /The buyer has been told and Cleer is calling them/);
    const termii = posts.filter(p => p.url.includes('termii.com')), call = posts.find(p => p.url.includes('voice.africastalking.com/call'));
    assert.ok(termii.some(p => JSON.parse(p.body).to === buyerPhone.slice(1)), 'the buyer is texted through Termii');
    assert.ok(termii.some(p => JSON.parse(p.body).to === phone.slice(1)), 'the rider’s reply goes out through Termii');
    assert.equal(new URLSearchParams(call!.body).get('to'), buyerPhone, 'Africa’s Talking calls the buyer');
    // The buyer answers: Africa’s Talking asks what to say, and hears the words kept for this call, once.
    const answered = await at({ sessionId: 'ATVId_1', isActive: '1', direction: 'Outbound', callerNumber: '+2347000000001', destinationNumber: buyerPhone });
    assert.match(answered.body, /<Say>This is Cleer\. Your rider is at your gate with your parcel\. Please come out now, or call your rider on 0 8 0 3 5 5 5 1 2 3 4\.<\/Say>/);
    assert.match((await at({ sessionId: 'ATVId_1', isActive: '1', direction: 'Outbound', destinationNumber: buyerPhone })).body, /no active Cleer delivery/);
    // A call to the rider still gets the rider’s menu, and USSD answers in Africa’s Talking’s format.
    assert.match((await at({ sessionId: 'ATVId_2', isActive: '1', direction: 'Outbound', destinationNumber: phone })).body, /<GetDigits[^>]*><Say>This is Cleer\. Delivery A B C 1 2 3\./);
    assert.match((await at({ sessionId: 'u1', serviceCode: '*384*2536#', phoneNumber: phone, text: '' })).body, /^CON .*5\. At the gate/s);
  } finally {
    globalThis.fetch = realFetch;
    for (const k of Object.keys(process.env)) if (!(k in keep)) delete process.env[k];
    Object.assign(process.env, keep);
  }
});

test('with Termii alone no call is promised: the rider is told to call the buyer', async () => {
  db.seed('User', { id: 'buyer', firstName: 'Tunde', phoneNumber: '+2348030000777', isPhoneVerified: true });
  db.seed('Shipment', { ...shipment(), status: 'OUT_FOR_DELIVERY' });
  const keep = { ...process.env }, realFetch = globalThis.fetch;
  Object.assign(process.env, { MESSAGING_PROVIDER: 'termii', TERMII_SMS_ENABLED: 'true', TERMII_SMS_BASE_URL: 'https://v4.api.termii.com', TERMII_API_KEY: 'termii-key', MESSAGING_INBOUND_SECRET: 's3cret' });
  delete process.env.MESSAGING_VOICE_PROVIDER;
  globalThis.fetch = (async () => Response.json({ code: 'ok', message_id: '1' })) as typeof fetch;
  try {
    const r: any = await gateway({ requestContext: { http: { method: 'POST' }, domainName: 'rider.example.test' }, rawPath: '/', rawQueryString: '', headers: { 'content-type': 'application/x-www-form-urlencoded', 'x-cleer-inbound-secret': 's3cret' },
      body: new URLSearchParams({ sessionId: 'u', serviceCode: '*384#', phoneNumber: phone, text: '5' }).toString(), isBase64Encoded: false } as any, {} as any, () => {});
    assert.equal(String(r.body), 'END The buyer has been told. If they don’t come out in 10 minutes, you can take it back.');
    assert.equal(db.rows('HandoverCode').filter((x: any) => String(x.id).startsWith('call:')).length, 0, 'nothing kept for a call that can’t be placed');
    const r2: any = await gateway({ requestContext: { http: { method: 'POST' }, domainName: 'rider.example.test' }, rawPath: '/', rawQueryString: '', headers: { 'content-type': 'application/x-www-form-urlencoded', 'x-cleer-inbound-secret': 's3cret' },
      body: new URLSearchParams({ sessionId: 'u', serviceCode: '*384#', phoneNumber: phone, text: '6*1' }).toString(), isBase64Encoded: false } as any, {} as any, () => {});
    assert.match(String(r2.body), /^END Wait at the gate a little longer and call the buyer\./);
  } finally {
    globalThis.fetch = realFetch;
    for (const k of Object.keys(process.env)) if (!(k in keep)) delete process.env[k];
    Object.assign(process.env, keep);
  }
});
