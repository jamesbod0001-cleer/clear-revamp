import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { applyRiderOp, RIDER_CALLING_BUYER } from '../functions/shared/rider-ops';
import { hashHandoverCode } from '../functions/shared/proof-chain';
import { kmBetween, riderWebAction } from '../functions/shared/rider-web';
import { savedRiderBank } from '../functions/shared/rider-payments';
import { riderText } from '../functions/shared/rider-texts';
import { sha256 } from '../functions/shared/proof-chain';

const KEY = 'k';
const RIDER = '+2348035551234';
const token = 'b'.repeat(43);

/** A rider job on its way back to the seller, with the seller's 4-digit code 4829. */
function returning(status = 'RETURNING') {
  const db = new FakeDb();
  db.seed('Shipment', { id: 's', agreementId: 'a', method: 'RIDER', status, riderPhone: RIDER, riderRef: 'ABC123', riderName: 'Musa', sellerId: 'seller', buyerId: 'buyer',
    participants: ['buyer', 'seller'], pickupCodeHash: hashHandoverCode('4829', KEY) });
  db.seed('Agreement', { id: 'a', status: 'IN_PROGRESS', activeShipmentId: 's' });
  db.seed('User', { id: 'buyer', firstName: 'Tunde', phoneNumber: '+2348030000142', isPhoneVerified: true });
  db.seed('RiderAccess', { id: sha256(token), shipmentId: 's', phone: RIDER, expiresAt: new Date(Date.now() + 60_000).toISOString() });
  return db;
}
const quiet = async <T>(run: () => Promise<T>, said: string[] = []) => {
  const log = console.log; console.log = (...a: any[]) => { said.push(a.map(String).join(' ')); };
  try { return await run(); } finally { console.log = log; }
};

test('back with the seller: only the seller’s own code ends a return, and only while the parcel is coming back', async () => {
  const db = returning();
  const client = db.client();
  const s = () => db.table('Shipment').get('s')!;
  assert.match(await applyRiderOp(client, s(), '8', '', 'RIDER_WEB', KEY), /Ask the seller for their 4-digit code/);
  assert.match(await applyRiderOp(client, s(), '8', '1111', 'RIDER_WEB', KEY), /doesn’t match/);
  assert.equal(s().status, 'RETURNING', 'a wrong code changes nothing');
  assert.equal(await applyRiderOp(client, s(), '8', '4829', 'RIDER_WEB', KEY), 'Parcel returned. Thank you.');
  assert.equal(s().status, 'RETURNED');
  assert.equal(db.rows('DeliveryEvent').at(-1)!.type, 'RETURNED');
  assert.deepEqual(db.rows('Activity').map((x: any) => x.userId).sort(), ['buyer', 'seller']);
  // Not on the way back: the step is refused, even with the right code.
  const moving = returning('OUT_FOR_DELIVERY');
  assert.match(await applyRiderOp(moving.client(), moving.table('Shipment').get('s'), '8', '4829', 'RIDER_SMS', KEY), /not on its way back/);
  assert.equal(moving.table('Shipment').get('s')!.status, 'OUT_FOR_DELIVERY');
});

test('a parcel going back gets a new seller code: the pickup code the rider already typed cannot end the return', async () => {
  const db = returning('OUT_FOR_DELIVERY');
  const client = db.client();
  const s = () => db.table('Shipment').get('s')!;
  await quiet(() => applyRiderOp(client, s(), '6', 'REFUSED', 'RIDER_WEB', KEY));
  assert.equal(s().status, 'RETURNING');
  assert.notEqual(s().pickupCodeHash, hashHandoverCode('4829', KEY), 'the pickup code was replaced');
  assert.match(await applyRiderOp(client, s(), '8', '4829', 'RIDER_WEB', KEY), /doesn’t match/);
  assert.equal(s().status, 'RETURNING');
  assert.match(db.rows('Activity').find((x: any) => x.userId === 'seller')!.supportingText, /new 4-digit code/);
  // The seller's screen shows the new code; typed by the rider, it ends the return.
  const { pickupCodeFor } = await import('../functions/shared/rider-web');
  const fresh = await pickupCodeFor(client, s(), KEY);
  assert.match(fresh ?? '', /^\d{4}$/);
  assert.equal(await applyRiderOp(client, s(), '8', fresh!, 'RIDER_WEB', KEY), 'Parcel returned. Thank you.');
  assert.equal(s().status, 'RETURNED');
});

test('five wrong tries at the seller’s code lock it and tell staff, even for the right code', async () => {
  const db = returning();
  const client = db.client();
  const s = () => db.table('Shipment').get('s')!;
  for (const guess of ['0001', '0002', '0003', '0004', '0005']) assert.match(await applyRiderOp(client, s(), '8', guess, 'RIDER_WEB', KEY), /doesn’t match/);
  assert.match(await applyRiderOp(client, s(), '8', '4829', 'RIDER_WEB', KEY), /Too many wrong codes/);
  assert.equal(s().status, 'RETURNING');
  assert.equal(db.rows('ExceptionCase').filter((c: any) => /^SELLER-CODE-LOCK-s-/.test(c.id)).length, 1);
  // Pickup is counted the same way.
  const pickup = returning('BOOKED'), pc = pickup.client(), ps = () => pickup.table('Shipment').get('s')!;
  for (const guess of ['0001', '0002', '0003', '0004', '0005']) assert.match(await applyRiderOp(pc, ps(), '1', guess, 'RIDER_WEB', KEY), /doesn’t match/);
  assert.match(await applyRiderOp(pc, ps(), '1', '4829', 'RIDER_WEB', KEY), /Too many wrong codes/);
  assert.equal(ps().status, 'BOOKED');
});

test('the rider page’s “Back with the seller” needs a 4-digit code before anything is tried', async () => {
  const db = returning();
  const calls: string[] = [];
  const apply = async (_s: any, op: string, arg: string) => { calls.push(`${op}:${arg}`); return 'ok'; };
  await assert.rejects(riderWebAction(db.client(), { riderToken: token, action: 'returned', code: '12' }, apply, undefined, KEY), /CODE_REQUIRED/);
  await assert.rejects(riderWebAction(db.client(), { riderToken: token, action: 'returned', code: '12345' }, apply, undefined, KEY), /CODE_REQUIRED/);
  await riderWebAction(db.client(), { riderToken: token, action: 'returned', code: '4829' }, apply, undefined, KEY);
  assert.deepEqual(calls, ['8:4829']);
});

test('a buyer who isn’t picking up gets a call from Cleer; other reasons don’t call anyone', async () => {
  const said: string[] = [];
  const unreachable = returning('OUT_FOR_DELIVERY');
  const r = await quiet(() => applyRiderOp(unreachable.client(), unreachable.table('Shipment').get('s'), '6', 'UNREACHABLE', 'RIDER_WEB', KEY), said);
  assert.equal(r, RIDER_CALLING_BUYER);
  const call = said.find(l => l.startsWith('[VOICE mock]'));
  assert.ok(call && call.includes('+2348030000142'), 'the buyer is called');
  assert.match(call!, /0 8 0 3 5 5 5 1 2 3 4/, 'with the rider’s number read out digit by digit');
  const refused = returning('OUT_FOR_DELIVERY');
  const said2: string[] = [];
  await quiet(() => applyRiderOp(refused.client(), refused.table('Shipment').get('s'), '6', 'REFUSED', 'RIDER_WEB', KEY), said2);
  assert.ok(!said2.some(l => l.startsWith('[VOICE mock]')), 'a refusal is not a reason to call');
  // A buyer whose number isn't verified is never called.
  const unverified = returning('OUT_FOR_DELIVERY');
  unverified.seed('User', { id: 'buyer', firstName: 'Tunde', phoneNumber: '+2348030000142', isPhoneVerified: false });
  const said3: string[] = [];
  assert.match(await quiet(() => applyRiderOp(unverified.client(), unverified.table('Shipment').get('s'), '6', 'UNREACHABLE', 'RIDER_WEB', KEY), said3), /Wait up to an hour/);
  assert.ok(!said3.some(l => l.startsWith('[VOICE mock]')));
});

test('the bank a rider was paid to before is reused only while it is still theirs and they are still verified', async () => {
  const db = new FakeDb();
  db.seed('Agreement', { id: 'old', recipientId: 'r1', serviceKind: 'RIDER_DELIVERY', recipientAccountNumber: '0123453321', recipientBankCode: '999992', createdAt: '2026-12-01T00:00:00Z' });
  db.seed('Agreement', { id: 'new', recipientId: 'r1', serviceKind: 'RIDER_DELIVERY', createdAt: '2026-12-09T00:00:00Z' });
  db.seed('PayoutDestination', { accountNumber: '0123453321', bankCode: '999992', userId: 'r1', bankName: 'Opay' });
  const client = db.client();
  const rider = { id: 'r1', kycTier: 'NIN', accountStatus: 'ACTIVE' };
  assert.deepEqual(await savedRiderBank(client, rider, 'new'), { accountNumber: '0123453321', bankCode: '999992', bankName: 'Opay' });
  assert.equal(await savedRiderBank(client, { ...rider, kycTier: 'BASIC' }, 'new'), null, 'not verified: asked again');
  assert.equal(await savedRiderBank(client, { ...rider, accountStatus: 'FROZEN' }, 'new'), null, 'frozen: never paid');
  assert.equal(await savedRiderBank(client, null, 'new'), null);
  // The account now belongs to someone else: never reused.
  db.seed('PayoutDestination', { accountNumber: '0123453321', bankCode: '999992', userId: 'someone-else', bankName: 'Opay' });
  assert.equal(await savedRiderBank(client, rider, 'new'), null);
  // Only a rider fee counts: another kind of deal paid to them is never used to pick their bank.
  const other = new FakeDb();
  other.seed('Agreement', { id: 'sale', recipientId: 'r1', serviceKind: 'GOODS', recipientAccountNumber: '0123453321', recipientBankCode: '999992' });
  other.seed('PayoutDestination', { accountNumber: '0123453321', bankCode: '999992', userId: 'r1' });
  assert.equal(await savedRiderBank(other.client(), rider, 'new'), null);
});

test('drop-off distance is a straight-line estimate and never guessed from a missing or bad pin', () => {
  assert.equal(kmBetween({ lat: 6.6018, lng: 3.3515 }, { lat: 6.6018, lng: 3.3515 }), 0);
  const km = kmBetween({ lat: 6.6018, lng: 3.3515 }, { lat: 6.5944, lng: 3.3891 })!;
  assert.ok(km > 4 && km < 4.5, `Allen Avenue to Adeniyi Jones is about 4 km, got ${km}`);
  assert.equal(kmBetween({ lat: 6.6, lng: 3.3 }, {}), null);
  assert.equal(kmBetween(null, { lat: 6.6, lng: 3.3 }), null);
  assert.equal(kmBetween({ lat: 95, lng: 3.3 }, { lat: 6.6, lng: 3.3 }), null);
  assert.equal(kmBetween({ lat: Number.NaN, lng: 3.3 }, { lat: 6.6, lng: 3.3 }), null);
});

test('a basic phone is told to dial only the USSD code this deployment has, and never one that isn’t live', () => {
  const v = { ref: '7KQ2', seller: 'Adaeze', area: 'Allen Avenue, Ikeja' };
  assert.equal(riderText('en', 'basic', v), 'Cleer job 7KQ2: pick up a parcel from Adaeze, Allen Avenue, Ikeja. Reply PICKUP 7KQ2 and the seller’s code · GATE 7KQ2 at the buyer’s gate · DELIVERED 7KQ2 and the buyer’s code');
  assert.match(riderText('en', 'basic', { ...v, ussd: '*123*45#' }), /^Cleer job 7KQ2: pick up a parcel from Adaeze, Allen Avenue, Ikeja\. Dial \*123\*45# · 1 Picked up · 5 At the gate · 3 Delivered \(buyer’s code\)$/);
  for (const lang of ['pcm', 'yo', 'ha', 'ig']) assert.doesNotMatch(riderText(lang, 'basic', v), /\*347|Dial/, lang);
  assert.equal(riderText('en', 'paid', { ref: '7KQ2', fee: '₦2,500', bank: 'Opay •••• 3321' }), 'Cleer job 7KQ2: ₦2,500 sent to your bank Opay •••• 3321. From now on your fee goes straight to this account.');
});

test('the rider’s wait wording is plain: no “secured held safely” before the fee is paid', async () => {
  const db = returning('BOOKED');
  db.seed('Shipment', { ...db.table('Shipment').get('s'), riderFeeAgreementId: 'fee' });
  db.seed('Agreement', { id: 'fee', status: 'AWAITING_FUNDING', serviceKind: 'RIDER_DELIVERY', deliveryShipmentId: 's' });
  const r = await applyRiderOp(db.client(), db.table('Shipment').get('s'), '1', '4829', 'RIDER_USSD', KEY);
  assert.equal(r, 'Wait: your delivery fee hasn’t been paid yet. Don’t pick up.');
  assert.equal(db.table('Shipment').get('s')!.status, 'BOOKED');
});

test('rider chat: a wrong seller’s code on the way back is refused, never reported as “returned”', async () => {
  // Found by driving the WhatsApp chat against the real backend: a wrong code was answered “Parcel returned”.
  const { riderChatOp } = await import('../functions/shared/rider-chat-ops');
  const db = returning();
  const apply = (s: any, op: string, arg: string, source: string) => applyRiderOp(db.client(), s, op, arg, source, KEY);
  const wrong = await riderChatOp(db.client(), { op: 'act', phone: RIDER, shipmentId: 's', action: 'returned', code: '1111' }, apply, KEY);
  assert.equal(wrong.ok, false); assert.equal(wrong.wrongCode, true);
  assert.equal(db.table('Shipment').get('s')!.status, 'RETURNING');
  const right = await riderChatOp(db.client(), { op: 'act', phone: RIDER, shipmentId: 's', action: 'returned', code: '4829' }, apply, KEY);
  assert.equal(right.ok, true);
  assert.equal(db.table('Shipment').get('s')!.status, 'RETURNED');
});

test('RWA-Everyone: buyer and seller see each rider step in the timeline, and who recorded it', async () => {
  const db = returning('BOOKED');
  db.seed('Agreement', { id: 'a', status: 'FUNDED', activeShipmentId: 's' });
  const client = db.client();
  const s = () => db.table('Shipment').get('s')!;
  const apply = (sh: any, op: string, arg: string, source: string) => applyRiderOp(client, sh, op, arg, source, KEY);
  const act = (action: string, extra: any = {}) => quiet(() => riderWebAction(client, { riderToken: token, action, ...extra }, apply, undefined, KEY));
  await act('accept');
  await act('accept'); // a second tap records nothing more
  await act('arrived');
  await act('pickup', { code: '4829' });
  const events = db.rows('DeliveryEvent').map((e: any) => [e.type, e.source, e.note ?? null]);
  assert.deepEqual(events, [
    ['RIDER_ACCEPTED', 'RIDER_WEB', null],
    ['RIDER_AT_PICKUP', 'RIDER_WEB', null],
    ['PICKED_UP', 'RIDER_WEB', 'Seller’s 4-digit code accepted'],
  ]);
  assert.equal(s().status, 'PICKED_UP');
  // The proof chain still holds with the new steps in it.
  const { verifyChain } = await import('../functions/shared/proof-chain');
  assert.deepEqual(verifyChain(db.rows('DeliveryEvent')), { ok: true });
});
