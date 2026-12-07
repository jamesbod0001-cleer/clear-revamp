import test from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { FezCourier, fezStateOf, fezStatus } from '../functions/shared/providers/fez';
import { cleanPlace } from '../functions/shared/courier-quote';

// Real sandbox responses captured 25 Nov 2026 (identifiers and tokens replaced).
const LOGIN = { status: 'Success', description: 'Login Successful', authDetails: { authToken: 'tok-1', expireToken: '2026-11-25 09:04:44', timezone: 'Africa/Lagos' }, orgDetails: { 'secret-key': 'org-key' } };
const COST_FCT = { status: 'Success', description: 'Cost Fetched Successfully', Cost: { state: 'FCT', cost: 1827.5 }, cost: { state: 'FCT', cost: 1827.5 }, vat: { vatAmount: 127.5, vatPercent: 7.5 }, surcharge: { hasSurcharge: true, totalAmount: 170 }, totalCost: 1997.5 };
const NO_FUNDS = (id: string) => ({ status: 'Error', description: 'Error creating orders', orderNos: { [id]: 'Insufficient wallet balance. Please fund your wallet to continue with this order.' }, duplicateUniqueIds: [] });

type Call = { url: string; headers: any; body: any };
function courier(handler: (c: Call) => unknown, nowMs = Date.parse('2026-11-25T07:00:00Z'), secret = '') {
  const calls: Call[] = [];
  const fetchImpl = (async (url: any, init: any) => {
    const c = { url: String(url), headers: init.headers, body: init.body ? JSON.parse(init.body) : undefined };
    calls.push(c);
    const out: any = handler(c);
    return new Response(JSON.stringify(out), { status: out?.__status ?? 200 });
  }) as typeof fetch;
  return { calls, fez: new FezCourier('https://apisandbox.fezdelivery.co/v1/', 'user', 'pw', secret, fetchImpl, () => nowMs) };
}
const lagos = { name: 'Shop', address: '12 Allen Ave, Ikeja, Lagos' };
const abuja = { name: 'Buyer', address: '5 Gwarinpa Estate, Abuja', phone: '+2348000000001' };

test('states are read from the address, Abuja means FCT, and anything ambiguous is refused', () => {
  assert.equal(fezStateOf(lagos), 'Lagos');
  assert.equal(fezStateOf(abuja), 'FCT');
  assert.equal(fezStateOf({ name: 'x', address: 'Garki, FCT' }), 'FCT');
  assert.equal(fezStateOf({ name: 'x', address: '1 Kano Road, Lagos' }), null);
  assert.equal(fezStateOf({ name: 'x', address: '12 Allen Ave, Ikeja' }), null);
  assert.equal(fezStateOf({ name: 'x', address: '12 Allen Ave, Ikeja', state: 'Lagos' }), 'Lagos');
  assert.equal(fezStateOf({ name: 'x', address: 'Ogun Street, Oyo' }), null);
});

test('the quote sends one object (not an array), the login secret key, and prices at totalCost', async () => {
  const { fez, calls } = courier(c => c.url.endsWith('/user/authenticate') ? LOGIN : COST_FCT);
  const [q] = await fez.quote(lagos, abuja, 1.2);
  assert.equal(q.price, 1997.5);
  assert.equal(q.provider, 'fez');
  const cost = calls.find(c => c.url.endsWith('/order/cost'))!;
  assert.equal(cost.url, 'https://apisandbox.fezdelivery.co/v1/order/cost');
  assert.deepEqual(cost.body, { state: 'FCT', pickUpState: 'Lagos', weight: 2 });
  assert.equal(cost.headers.Authorization, 'Bearer tok-1');
  assert.equal(cost.headers['secret-key'], 'org-key');
});

test('Fez prices the wrong state (the array-body bug) or a broken response: no quote is trusted', async () => {
  const kano = { ...COST_FCT, cost: { state: 'Kano', cost: 5375 }, totalCost: 5875 };
  await assert.rejects(courier(c => c.url.endsWith('authenticate') ? LOGIN : kano).fez.quote(lagos, abuja, 2), /invalid/);
  await assert.rejects(courier(c => c.url.endsWith('authenticate') ? LOGIN : { ...COST_FCT, totalCost: 'free' }).fez.quote(lagos, abuja, 2), /invalid/);
  await assert.rejects(courier(c => c.url.endsWith('authenticate') ? LOGIN : { ...COST_FCT, totalCost: 10.005 }).fez.quote(lagos, abuja, 2), /invalid/);
  assert.deepEqual(await courier(() => LOGIN).fez.quote({ name: 'x', address: 'Ikeja' }, abuja, 2), []);
});

test('the sign-in token is reused until shortly before it expires, then renewed', async () => {
  let logins = 0;
  const handler = (c: Call) => c.url.endsWith('/user/authenticate') ? (logins++, LOGIN) : COST_FCT;
  const t0 = Date.parse('2026-11-25T07:00:00Z');
  const a = courier(handler, t0);
  await a.fez.quote(lagos, abuja, 2); await a.fez.quote(lagos, abuja, 2);
  assert.equal(logins, 1);
  const late = courier(handler, Date.parse('2026-11-25T08:04:00Z')); // 09:04:44 Lagos = 08:04:44 UTC; inside the 60 s margin
  await late.fez.quote(lagos, abuja, 2);
  assert.equal(logins, 2);
});

test('a bad sign-in never produces a session', async () => {
  await assert.rejects(courier(() => ({ status: 'Error', description: 'Invalid credentials' })).fez.quote(lagos, abuja, 2), /sign-in failed/);
});

test('an unfunded wallet is a definite refusal with its own error name, not an ambiguous booking', async () => {
  const { fez } = courier(c => c.url.endsWith('authenticate') ? LOGIN : NO_FUNDS('cleer-A1-' + c.body?.[0]?.uniqueID?.split('-').pop()));
  const quoteId = `fez|FCT|Lagos|2|123|50000`;
  await assert.rejects(fez.book(quoteId, { ...lagos, phone: '08000000002' }, abuja, { agreementId: 'A1', description: 'x' }),
    (e: any) => e.name === 'COURIER_WALLET_LOW' && /Insufficient wallet/.test(e.message));
});

test('booking builds the documented request, converts phones, and refuses forged quote references', async () => {
  const { fez, calls } = courier(c => c.url.endsWith('authenticate') ? LOGIN : { status: 'Success', orderNos: { 'cleer-A1-123': 'ABC123XYZ' }, duplicateUniqueIds: [] });
  const b = await fez.book('fez|FCT|Lagos|2|123|50000', { ...lagos, phone: '+2348000000002' }, abuja, { agreementId: 'A1', description: 'x' });
  assert.equal(b.providerRef, 'ABC123XYZ');
  const order = calls.find(c => c.url.endsWith('/v1/order'))!.body[0];
  assert.equal(order.uniqueID, 'cleer-A1-123');
  assert.equal(order.recipientPhone, '08000000001');
  assert.equal(order.senderPhone, '08000000002');
  assert.equal(order.recipientState, 'FCT');
  assert.equal(order.pickUpState, 'Lagos');
  assert.equal(order.thirdparty, 'true');
  assert.equal(order.valueOfItem, '50000');
  await assert.rejects(fez.book('fez|FCT|Lagos|2|123', { ...lagos, phone: '08000000002' }, abuja, { agreementId: 'A1', description: 'x' }), /invalid/);
  await assert.rejects(fez.book('fez|Atlantis|Lagos|2|1|50000', lagos, abuja, { agreementId: 'A1', description: 'x' }), /invalid/);
  await assert.rejects(fez.book('fez|FCT|Lagos|2|123|50000', lagos, { name: 'B', address: 'x' }, { agreementId: 'A1', description: 'x' }), (e: any) => e.name === 'COURIER_REJECTED');
  const bad = courier(c => c.url.endsWith('authenticate') ? LOGIN : { status: 'Success', orderNos: { 'cleer-A1-123': 'bad ref!' } });
  await assert.rejects(bad.fez.book('fez|FCT|Lagos|2|123|50000', { ...lagos, phone: '08000000002' }, abuja, { agreementId: 'A1', description: 'x' }), /invalid/);
});

test('Fez statuses map onto Cleer statuses, and unknown ones map to nothing', () => {
  assert.equal(fezStatus('Pending Pick-Up'), 'BOOKED');
  assert.equal(fezStatus('Picked-Up'), 'PICKED_UP');
  assert.equal(fezStatus('Dispatched'), 'IN_TRANSIT');
  assert.equal(fezStatus('Delivered'), 'DELIVERED');
  for (const failed of ['Returned', 'Failed Pick-Up', 'Rejected At Drop-off']) assert.equal(fezStatus(failed), 'FAILED');
  assert.equal(fezStatus('Teleported'), null);
});

test('the capabilities match Fez terms: ₦200,000 cap, no same-day or perishables', () => {
  const c = courier(() => LOGIN).fez.capabilities;
  assert.equal(c.liabilityCapNgn, 200_000);
  assert.equal(c.sameDay, false);
  assert.equal(c.handoverCode, false);
});

test('webhooks are refused until the signing algorithm is confirmed; then only a fresh, correctly keyed event passes', () => {
  const nowMs = Date.parse('2026-11-25T07:00:00Z'), stamp = String(Math.floor(nowMs / 1000));
  const body = JSON.stringify({ orderNumber: 'ABC123', status: 'Delivered' });
  const sign = (s: string, t = stamp) => createHmac('sha256', s).update(`ABC123Delivered${t}`).digest('hex');
  const { fez } = courier(() => LOGIN, nowMs, 'whsec');
  delete process.env.FEZ_WEBHOOK_VERIFIED;
  assert.throws(() => fez.parseWebhook({ 'x-signature': sign('whsec'), 'x-timestamp': stamp }, body), /BAD_SIGNATURE/);
  process.env.FEZ_WEBHOOK_VERIFIED = 'true';
  try {
    const ok = fez.parseWebhook({ 'x-signature': sign('whsec'), 'x-timestamp': stamp }, body);
    assert.deepEqual(ok.map(u => [u.providerRef, u.status]), [['ABC123', 'DELIVERED']]);
    assert.throws(() => fez.parseWebhook({ 'x-signature': sign('wrong'), 'x-timestamp': stamp }, body), /BAD_SIGNATURE/);
    assert.throws(() => fez.parseWebhook({ 'x-timestamp': stamp }, body), /BAD_SIGNATURE/);
    const old = String(Number(stamp) - 3600);
    assert.throws(() => fez.parseWebhook({ 'x-signature': sign('whsec', old), 'x-timestamp': old }, body), /BAD_SIGNATURE/);
    assert.throws(() => courier(() => LOGIN, nowMs, '').fez.parseWebhook({ 'x-signature': sign(''), 'x-timestamp': stamp }, body), /BAD_SIGNATURE/);
  } finally { delete process.env.FEZ_WEBHOOK_VERIFIED; }
});

test('the app can send a state with each address and it survives cleaning', () => {
  assert.equal(cleanPlace({ name: 'Shop', address: '12 Allen Ave', state: 'Lagos' }).state, 'Lagos');
  assert.equal(cleanPlace({ name: 'Shop', address: '12 Allen Ave' }).state, undefined);
});

// Real sandbox replies captured 26 Nov 2026 (booking 3VBR26112632, then cancelled).
const BOOKED = { status: 'Success', description: 'Order Successfully Created', orderNos: { 'cleer-A1-123': '3VBR26112632' }, duplicateUniqueIds: [] };
const TRACK = { status: 'Success', description: 'History Fetched', order: { orderNo: '3VBR26112632', orderStatus: 'Pending Pick-Up', proofOfDelivery: null },
  history: [{ orderStatus: 'Pending Pick-Up', statusCreationDate: '2026-11-26 05:59:33', statusDescription: 'Your item is yet to be picked up' }] };

test('the quote carries the declared value, and the real booking, tracking and cancel replies are read correctly', async () => {
  const q = courier(c => c.url.endsWith('authenticate') ? LOGIN : COST_FCT);
  const [quote] = await q.fez.quote(lagos, abuja, 2, 49_999.6);
  assert.match(quote.quoteId, /\|50000$/);
  const { fez } = courier(c => c.url.endsWith('authenticate') ? LOGIN : c.url.endsWith('/order') ? BOOKED : c.url.includes('/order/track/') ? TRACK : { status: 'Success', description: 'Order Successfully Cancelled' });
  assert.equal((await fez.book('fez|Lagos|Lagos|2|123|50000', { ...lagos, phone: '08000000002' }, { name: 'B', address: '4 Admiralty Way, Lekki, Lagos', phone: '08000000001' }, { agreementId: 'A1', description: 'x' })).providerRef, '3VBR26112632');
  const t = await fez.track('3VBR26112632');
  assert.equal(t?.status, 'BOOKED');
  assert.equal(t?.occurredAt, '2026-11-26T04:59:33.000Z'); // Fez's own time, Lagos is UTC+1
  assert.equal(t?.note, 'Your item is yet to be picked up');
  await fez.cancel('3VBR26112632');
});
