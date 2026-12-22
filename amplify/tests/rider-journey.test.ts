import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { applyRiderOp, RIDER_CALLING_BUYER } from '../functions/shared/rider-ops';
import { hashHandoverCode } from '../functions/shared/proof-chain';
import { kmBetween, riderWebAction, pickupCodeFor } from '../functions/shared/rider-web';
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

test('the rider cannot confirm a return with the old pickup code over SMS or the web', async () => {
  const db = returning();
  const client = db.client();
  const shipment = db.table('Shipment').get('s')!;
  assert.match(await applyRiderOp(client, shipment, '8', '4829', 'RIDER_SMS', KEY), /Ask the seller/);
  // The page passes the code on; the pickup code is refused there because no return code was ever made.
  const apply = (sh: any, op: string, arg: string, src: string) => applyRiderOp(client, sh, op, arg, src, KEY);
  const result = await riderWebAction(client, { riderToken: token, action: 'returned', code: '4829' }, apply, undefined, KEY);
  assert.match(result.message, /Ask the seller/);
  assert.equal(db.table('Shipment').get('s')!.status, 'RETURNING');
});

test('five wrong tries at the seller’s pickup code lock it and tell staff, even for the right code', async () => {
  const db = returning('BOOKED'), client = db.client(), s = () => db.table('Shipment').get('s')!;
  for (const guess of ['0001', '0002', '0003', '0004', '0005']) assert.match(await applyRiderOp(client, s(), '1', guess, 'RIDER_WEB', KEY), /doesn’t match/);
  assert.match(await applyRiderOp(client, s(), '1', '4829', 'RIDER_WEB', KEY), /Too many wrong codes/);
  assert.equal(s().status, 'BOOKED');
  assert.equal(db.rows('ExceptionCase').filter((c: any) => /^SELLER-CODE-LOCK-s-/.test(c.id)).length, 1);
  // A few wrong tries do not stop the right code.
  const ok = returning('BOOKED'), oc = ok.client();
  assert.match(await applyRiderOp(oc, ok.table('Shipment').get('s')!, '1', '0001', 'RIDER_WEB', KEY), /doesn’t match/);
  await applyRiderOp(oc, ok.table('Shipment').get('s')!, '1', '4829', 'RIDER_WEB', KEY);
  assert.equal(ok.table('Shipment').get('s')!.status, 'PICKED_UP');
});

test('a buyer who isn’t picking up gets a call from Cleer; other reasons don’t call anyone', async () => {
  const said: string[] = [];
  const unreachable = returning('OUT_FOR_DELIVERY');
  // The rider has waited at the gate for the full door wait (RULES.deliveryReturns.doorWaitMs).
  const atGate = (db: any) => db.seed('DeliveryEvent', { id: 'door', shipmentId: 's', agreementId: 'a', type: 'AT_DOOR', source: 'RIDER_WEB', occurredAt: new Date(Date.now() - 11 * 60_000).toISOString() });
  atGate(unreachable);
  const r = await quiet(() => applyRiderOp(unreachable.client(), unreachable.table('Shipment').get('s'), '6', 'UNREACHABLE', 'RIDER_WEB', KEY), said);
  assert.equal(r, RIDER_CALLING_BUYER);
  // The call is kept in the proof chain: a trip back is only charged to a buyer Cleer itself tried to reach.
  assert.ok(unreachable.rows('DeliveryEvent').some((e: any) => e.type === 'ADMIN_NOTE' && e.note === 'Cleer called the buyer'));
  const call = said.find(l => l.startsWith('[VOICE mock]'));
  assert.ok(call && call.includes('+2348030000142'), 'the buyer is called');
  assert.match(call!, /0 8 0 3 5 5 5 1 2 3 4/, 'with the rider’s number read out digit by digit');
  const refused = returning('OUT_FOR_DELIVERY');
  const said2: string[] = [];
  await quiet(() => applyRiderOp(refused.client(), refused.table('Shipment').get('s'), '6', 'REFUSED', 'RIDER_WEB', KEY), said2);
  assert.ok(!said2.some(l => l.startsWith('[VOICE mock]')), 'a refusal is not a reason to call');
  assert.ok(!refused.rows('DeliveryEvent').some((e: any) => e.note === 'Cleer called the buyer'));
  // A buyer whose number isn't verified is never called.
  const unverified = returning('OUT_FOR_DELIVERY');
  atGate(unverified);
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
  // No USSD and no reply short code: the link, never replies that can't arrive.
  assert.equal(riderText('en', 'basic', { ...v, link: 'https://r.example/x' }), 'Cleer job 7KQ2: pick up a parcel from Adaeze, Allen Avenue, Ikeja. Open: https://r.example/x');
  // A shared short code: the code to text and Cleer's keyword before each word.
  process.env.SMS_REPLY_TO = '20345 cleer';
  try {
    assert.equal(riderText('en', 'basic', v), 'Cleer job 7KQ2: pick up a parcel from Adaeze, Allen Avenue, Ikeja. Text 20345: CLEER PICKUP 7KQ2 and the seller’s code · CLEER GATE 7KQ2 at the buyer’s gate · CLEER DELIVERED 7KQ2 and the buyer’s code');
    assert.equal(riderText('pcm', 'moved', { ref: '7KQ2', who: 'Tunde' }), 'Cleer work 7KQ2: buyer don change address. Carry am go give Tunde. You no fit go? Text CLEER NOADDRESS 7KQ2 to 20345.');
    process.env.SMS_REPLY_TO = '20345';
    assert.equal(riderText('en', 'movePaid', { ref: '7KQ2', who: 'Tunde' }), 'Cleer job 7KQ2: the buyer paid the extra. Deliver to Tunde. Can’t go there? Text NOADDRESS 7KQ2 to 20345.');
    process.env.SMS_REPLY_TO = 'CLEER';
    assert.doesNotMatch(riderText('en', 'moved', { ref: '7KQ2', who: 'Tunde' }), /NOADDRESS/, 'no digits, no short code');
  } finally { delete process.env.SMS_REPLY_TO; }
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

test('rider chat never confirms a return with the pickup code', async () => {
  const { riderChatOp } = await import('../functions/shared/rider-chat-ops');
  const db = returning();
  const client = db.client();
  const apply = (sh: any, op: string, arg: string, src: string) => applyRiderOp(client, sh, op, arg, src, KEY);
  const result = await riderChatOp(client, { op: 'act', phone: RIDER, shipmentId: 's', action: 'returned', code: '4829' }, apply, KEY);
  assert.match(result.message, /Ask the seller/);
  assert.equal(db.table('Shipment').get('s')!.status, 'RETURNING');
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

test('before pickup the rider can say the seller isn’t ready, or that they can’t do the job; nothing is paid or moved', async () => {
  const db = returning('BOOKED');
  const r1 = await quiet(() => applyRiderOp(db.client(), db.table('Shipment').get('s'), '4', 'SELLER_NOT_READY', 'RIDER_WEB', KEY));
  assert.match(r1, /The seller has been told you are waiting/);
  const r2 = await quiet(() => applyRiderOp(db.client(), db.table('Shipment').get('s'), '4', 'RIDER_CANT_GO', 'RIDER_WEB', KEY));
  assert.match(r2, /Cleer will arrange another rider/);
  assert.equal(db.table('Shipment').get('s')!.status, 'BOOKED', 'the job stays as it was until Cleer hands it back');
  assert.deepEqual(db.rows('DeliveryEvent').map((e: any) => e.note), ['Seller not here, or parcel not ready', 'Rider can’t do this job (bike broke down)']);
  assert.ok(db.rows('ExceptionCase').some((c: any) => /Hand the job back/.test(c.suggestedAction)));
  assert.equal(db.rows('Payout').length, 0);
  // Once the parcel is collected, these are not the right buttons.
  const later = returning('PICKED_UP');
  assert.match(await quiet(() => applyRiderOp(later.client(), later.table('Shipment').get('s'), '4', 'RIDER_CANT_GO', 'RIDER_WEB', KEY)), /problems before pickup/);
});

test('the return code: a new code is made when the rider couldn’t deliver; the old pickup code never confirms a return', async () => {
  const db = returning('OUT_FOR_DELIVERY');
  db.seed('HandoverCode', { id: 'x', hash: 'x' });
  const client = db.client();
  await quiet(() => applyRiderOp(client, db.table('Shipment').get('s'), '6', 'REFUSED', 'RIDER_WEB', KEY));
  const s = () => db.table('Shipment').get('s')!;
  assert.equal(s().status, 'RETURNING');
  assert.notEqual(s().pickupCodeHash, hashHandoverCode('4829', KEY), 'the pickup code is replaced');
  assert.ok(db.rows('DeliveryEvent').some((e: any) => e.type === 'ADMIN_NOTE' && e.note === 'Return code made'));
  const code = await pickupCodeFor(client, s(), KEY);
  assert.match(code ?? '', /^\d{4}$/, 'the seller’s app can show the new code');
  if (code !== '4829') assert.match(await quiet(() => applyRiderOp(client, s(), '8', '4829', 'RIDER_WEB', KEY)), /doesn’t match/);
  assert.match(await quiet(() => applyRiderOp(client, s(), '8', '', 'RIDER_WEB', KEY)), /return code/);
  assert.equal(await quiet(() => applyRiderOp(client, s(), '8', code!, 'RIDER_WEB', KEY)), 'Return confirmed. Thank you.');
  assert.equal(s().status, 'RETURNED');
  assert.ok(db.rows('DeliveryEvent').some((e: any) => e.type === 'RETURNED' && e.source === 'RIDER_WEB'));
});

test('at the gate: “Buyer not picking up” only after the door wait; two attempts in all', async () => {
  const db = returning('OUT_FOR_DELIVERY');
  const client = db.client();
  const s = () => db.table('Shipment').get('s')!;
  assert.match(await quiet(() => applyRiderOp(client, s(), '6', 'UNREACHABLE', 'RIDER_WEB', KEY)), /tap “I’m at the gate” first/);
  const said: string[] = [];
  assert.match(await quiet(() => applyRiderOp(client, s(), '5', '', 'RIDER_WEB', KEY), said), /Cleer is calling them\. If they don’t come out in 10 minutes/);
  assert.ok(said.some(l => l.startsWith('[VOICE mock]') && l.includes('at your gate')), 'Cleer calls the buyer at once');
  assert.match(await quiet(() => applyRiderOp(client, s(), '6', 'UNREACHABLE', 'RIDER_WEB', KEY)), /opens in 10 minutes/);
  assert.equal(s().status, 'OUT_FOR_DELIVERY', 'the rider keeps waiting');
  // A refusal at the door needs no wait.
  await quiet(() => applyRiderOp(client, s(), '6', 'REFUSED', 'RIDER_WEB', KEY));
  assert.equal(s().status, 'RETURNING');
  await quiet(() => applyRiderOp(client, s(), '7', '', 'RIDER_WEB', KEY));
  assert.equal(s().status, 'OUT_FOR_DELIVERY', 'one more try');
  await quiet(() => applyRiderOp(client, s(), '6', 'REFUSED', 'RIDER_WEB', KEY));
  assert.match(await quiet(() => applyRiderOp(client, s(), '7', '', 'RIDER_WEB', KEY)), /last try/);
  assert.equal(s().status, 'RETURNING', 'no third attempt');
});

test('seller not there: after the wait, the rider’s location at the seller’s address confirms the return', async () => {
  const db = returning('RETURNING');
  db.seed('DeliveryEvent', { id: 'nd', shipmentId: 's', agreementId: 'a', type: 'NOT_DELIVERED', source: 'RIDER_WEB', note: 'Buyer refused the item', occurredAt: new Date(Date.now() - 50 * 60_000).toISOString() });
  const client = db.client();
  const apply = (sh: any, op: string, arg: string, src: string) => applyRiderOp(client, sh, op, arg, src, KEY);
  const act = (extra: any) => riderWebAction(client, { riderToken: token, ...extra }, apply, undefined, KEY);
  await assert.rejects(act({ action: 'noSellerReturn', lat: 6.6, lng: 3.35 }), /I’m at the seller/);
  assert.match((await act({ action: 'atSeller', lat: 6.6, lng: 3.35 })).message, /within 30 minutes/);
  await assert.rejects(act({ action: 'noSellerReturn', lat: 6.6, lng: 3.35 }), /more minutes/);
  // 31 minutes later.
  const note = db.rows('DeliveryEvent').find((e: any) => e.note === 'Rider at the seller with the return')!;
  db.seed('DeliveryEvent', { ...note, occurredAt: new Date(Date.now() - 31 * 60_000).toISOString() });
  await assert.rejects(act({ action: 'noSellerReturn' }), /Turn on location/);
  assert.equal((await act({ action: 'noSellerReturn', lat: 6.6, lng: 3.35 })).message, 'Return confirmed. Thank you.');
  assert.equal(db.table('Shipment').get('s')!.status, 'RETURNED');
  assert.ok(db.rows('ExceptionCase').some((c: any) => /no return code/.test(c.summary)));
});

test('a return that stalls alerts the seller and staff at 2 hours, and is treated as lost at 6, once each', async () => {
  const { watchRiderReturns } = await import('../functions/shared/rider-return');
  const db = returning('RETURNING');
  db.seed('DeliveryEvent', { id: 'nd', shipmentId: 's', agreementId: 'a', type: 'NOT_DELIVERED', source: 'RIDER_WEB', occurredAt: new Date(Date.now() - 3 * 3_600_000).toISOString() });
  await watchRiderReturns(db.client());
  await watchRiderReturns(db.client());
  assert.deepEqual(db.rows('ExceptionCase').map((c: any) => c.id), ['RETURN-STUCK-s']);
  await watchRiderReturns(db.client(), Date.now() + 4 * 3_600_000);
  assert.deepEqual(db.rows('ExceptionCase').map((c: any) => c.id).sort(), ['RETURN-LOST-s', 'RETURN-STUCK-s']);
});

test('the extra for a second trip: free close by; further away the buyer pays first; refunded in full if the parcel goes back', async () => {
  const { currentExtra, extraFor } = await import('../functions/shared/rider-extra');
  const far = (db: any, lat: number) => db.seed('DeliveryEvent', { id: 'loc', shipmentId: 's', agreementId: 'a', type: 'LOCATION', source: 'RIDER_WEB', lat, lng: 3.35, occurredAt: new Date().toISOString() });
  const setUp = () => {
    const db = returning('RETURNING');
    db.seed('Agreement', { id: 'a', status: 'IN_PROGRESS', activeShipmentId: 's', senderId: 'buyer', recipientId: 'seller', amount: 28500, deliveryFee: 3500, shortCode: 'K7P2QX', participants: ['buyer', 'seller'] });
    db.seed('Shipment', { ...db.table('Shipment').get('s')!, riderUserId: 'rider-1', dropoff: { lat: 6.60, lng: 3.35 } });
    db.seed('DeliveryEvent', { id: 'nd', shipmentId: 's', agreementId: 'a', type: 'NOT_DELIVERED', source: 'RIDER_WEB', note: 'Buyer refused the item', occurredAt: new Date(Date.now() - 20 * 60_000).toISOString() });
    return db;
  };
  assert.equal(extraFor({ amount: 28500, deliveryFee: 3500 }), 1750, 'half the delivery fee');

  // About 1 km away: going again is free.
  const near = setUp(); far(near, 6.609);
  assert.equal(await quiet(() => applyRiderOp(near.client(), near.table('Shipment').get('s'), '7', '', 'RIDER_WEB', KEY)), 'Back on the way to the buyer.');

  // About 11 km away: the buyer is asked to pay first, once, and the rider keeps heading back.
  const db = setUp(); far(db, 6.70);
  const client = db.client();
  const s = () => db.table('Shipment').get('s')!;
  assert.match(await quiet(() => applyRiderOp(client, s(), '7', '', 'RIDER_WEB', KEY)), /the buyer pays ₦1,750 extra first/);
  assert.equal(s().status, 'RETURNING');
  const fee = await currentExtra(client, 's');
  assert.deepEqual([fee.senderId, fee.recipientId, fee.amount, fee.status, fee.serviceKind], ['buyer', 'rider-1', 1750, 'AWAITING_FUNDING', 'RIDER_DELIVERY']);
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'buyer' && /Pay ₦1,750 so your rider comes back/.test(x.heading)));
  assert.match(await quiet(() => applyRiderOp(client, s(), '7', '', 'RIDER_WEB', KEY)), /Waiting for the buyer to pay ₦1,750/);
  // Paid: the rider can go again.
  db.seed('Agreement', { ...db.table('Agreement').get(fee.id)!, status: 'FUNDED' });
  assert.equal(await quiet(() => applyRiderOp(client, s(), '7', '', 'RIDER_WEB', KEY)), 'Back on the way to the buyer.');
  // The second try fails and the parcel goes back: the extra is cancelled as a trip not made (fee back to the buyer).
  await quiet(() => applyRiderOp(client, s(), '6', 'REFUSED', 'RIDER_WEB', KEY));
  const { parcelBack } = await import('../functions/shared/rider-return');
  await parcelBack(client, s(), db.table('Agreement').get('a'), 'seller', 'SELLER_APP');
  const after = db.table('Agreement').get(fee.id)!;
  assert.deepEqual([after.status, after.cancelReason], ['CANCELLED', 'TRIP_NOT_MADE']);
});

test('a wrong address is the buyer’s to pay for: the trip back goes to the seller with no call needed', async () => {
  const { tripBackDue } = await import('../functions/shared/rider-trip-back');
  const at = (m: number) => new Date(Date.UTC(2026, 11, 21, 9, m)).toISOString();
  assert.equal(tripBackDue([{ type: 'NOT_DELIVERED', note: 'Wrong address', occurredAt: at(0) }]), true);
  assert.equal(tripBackDue([{ type: 'NOT_DELIVERED', note: 'Wrong address', occurredAt: at(0) }, { type: 'OUT_FOR_DELIVERY', occurredAt: at(5) }]), false, 'unless the rider went again');
  assert.equal(tripBackDue([{ type: 'NOT_DELIVERED', note: 'Buyer refused the item', occurredAt: at(0) }]), false, 'a refusal stays with staff');
});

test('the buyer gives a new address after a failed try: close by it is free and the rider is sent there; further away the buyer pays first', async () => {
  const { giveNewAddress, newAddressSince, needsExtra } = await import('../functions/shared/rider-new-address');
  const { openAddress } = await import('../functions/shared/courier-quote');
  const { buyerForRider } = await import('../functions/shared/rider-web');
  const setUp = (riderLat: number) => {
    const db = returning('RETURNING');
    db.seed('Agreement', { id: 'a', status: 'IN_PROGRESS', activeShipmentId: 's', senderId: 'buyer', recipientId: 'seller', amount: 28500, deliveryFee: 3500, shortCode: 'K7P2QX', participants: ['buyer', 'seller'] });
    db.seed('Shipment', { ...db.table('Shipment').get('s')!, riderUserId: 'rider-1', dropoff: { name: 'Lagos', state: 'Lagos', lat: 6.60, lng: 3.35 } });
    db.seed('DeliveryEvent', { id: 'nd', shipmentId: 's', agreementId: 'a', type: 'NOT_DELIVERED', source: 'RIDER_WEB', note: 'Wrong address', occurredAt: new Date(Date.now() - 20 * 60_000).toISOString() });
    db.seed('DeliveryEvent', { id: 'loc', shipmentId: 's', agreementId: 'a', type: 'LOCATION', source: 'RIDER_WEB', lat: riderLat, lng: 3.35, occurredAt: new Date(Date.now() - 60_000).toISOString() });
    return db;
  };
  const place = (lat?: number) => ({ name: 'Tunde', address: '14 Allen Avenue, Ikeja, Lagos', state: 'Lagos', phone: '+2348030000142', ...(lat ? { lat, lng: 3.35 } : {}) });
  assert.equal(needsExtra(2.5), false);
  assert.equal(needsExtra(4), true);
  assert.equal(needsExtra(null), true, 'an unknown distance is asked for, and refunded if not delivered');

  // About 1 km from the rider: no extra. The rider is texted and the seller told; the rider's page now shows the new street.
  const near = setUp(6.60);
  const texts: string[] = [];
  const out = await giveNewAddress(near.client(), near.table('Agreement').get('a'), near.table('Shipment').get('s'), place(6.609) as any, 'buyer', KEY,
    { tell: async (_to, body) => { texts.push(body); } });
  assert.deepEqual([out.area, out.km, out.extra], ['Lagos', 1, null]);
  assert.match(texts[0], /new address 1 km from you\. Open your Cleer link/);
  const saved = near.table('Shipment').get('s')!;
  assert.equal(openAddress(KEY, near.table('HandoverCode').get('s:newaddr')!.sealed)?.address, '14 Allen Avenue, Ikeja, Lagos', 'sealed where no app user can read it');
  assert.deepEqual([saved.dropoff.lat, saved.dropoff.address], [6.609, undefined], 'only the pin and area are kept in the open');
  const events = near.rows('DeliveryEvent');
  assert.equal(newAddressSince(events)?.area, 'Lagos');
  assert.equal((await buyerForRider(near.client(), near.table('Agreement').get('a'), saved, KEY)).address, '14 Allen Avenue, Ikeja, Lagos');
  assert.equal(await quiet(() => applyRiderOp(near.client(), near.table('Shipment').get('s'), '7', '', 'RIDER_WEB', KEY)), 'On the way to the new address. It’s on your page with the map.');
  assert.ok(near.rows('Activity').some((x: any) => x.userId === 'buyer' && /new address/.test(x.heading)));

  // About 11 km away: the buyer is asked for the extra first, and the rider can't go until it is paid.
  const far = setUp(6.70);
  const res = await giveNewAddress(far.client(), far.table('Agreement').get('a'), far.table('Shipment').get('s'), place(6.60) as any, 'buyer', KEY);
  assert.equal(res.extra, 1750);
  assert.match(await quiet(() => applyRiderOp(far.client(), far.table('Shipment').get('s'), '7', '', 'RIDER_WEB', KEY)), /Waiting for the buyer to pay ₦1,750/);

  // Not on the map: the extra is asked too, and going is blocked until it is paid, whatever the distance looks like.
  const lost = setUp(6.60);
  const r2 = await giveNewAddress(lost.client(), lost.table('Agreement').get('a'), lost.table('Shipment').get('s'), place() as any, 'buyer', KEY, { locate: async () => null });
  assert.deepEqual([r2.km, r2.extra], [null, 1750]);
  assert.match(await quiet(() => applyRiderOp(lost.client(), lost.table('Shipment').get('s'), '7', '', 'RIDER_WEB', KEY)), /Waiting for the buyer to pay/);

  // After the second failed try there is nothing left to redirect.
  const done = setUp(6.60);
  done.seed('DeliveryEvent', { id: 'nd2', shipmentId: 's', agreementId: 'a', type: 'NOT_DELIVERED', source: 'RIDER_WEB', note: 'Wrong address', occurredAt: new Date().toISOString() });
  await assert.rejects(giveNewAddress(done.client(), done.table('Agreement').get('a'), done.table('Shipment').get('s'), place(6.6) as any, 'buyer', KEY), /LAST_TRY/);
});

test('before the first try the buyer can change the address once: near applies at once, far waits for the extra, and the rider can say no', async () => {
  const { giveNewAddress, addressChange, declineMove, movedTo } = await import('../functions/shared/rider-new-address');
  const { currentExtra, riderMoveId } = await import('../functions/shared/rider-extra');
  const setUp = () => {
    const db = returning('OUT_FOR_DELIVERY');
    db.seed('Agreement', { id: 'a', status: 'IN_PROGRESS', activeShipmentId: 's', senderId: 'buyer', recipientId: 'seller', amount: 28500, deliveryFee: 3500, shortCode: 'K7P2QX', participants: ['buyer', 'seller'] });
    db.seed('Shipment', { ...db.table('Shipment').get('s')!, riderUserId: 'rider-1', dropoff: { name: 'Tunde', address: '3 Old Road, Yaba, Lagos', state: 'Lagos', lat: 6.60, lng: 3.35 } });
    return db;
  };
  const place = (lat: number) => ({ name: 'Tunde', address: '14 Allen Avenue, Ikeja, Lagos', state: 'Lagos', phone: '+2348030000142', lat, lng: 3.35 });

  // About 1 km from the first address: applied at once; the rider's page shows it with "can't go there".
  const near = setUp();
  const texts: string[] = [];
  const r = await giveNewAddress(near.client(), near.table('Agreement').get('a'), near.table('Shipment').get('s'), place(6.609) as any, 'buyer', KEY, { tell: async (_t, b) => { texts.push(b); } });
  assert.deepEqual([r.km, r.extra, r.pending], [1, null, false]);
  assert.match(texts[0], /the buyer changed the address \(1 km from the first\)\. Deliver to Tunde, 14 Allen Avenue, Ikeja, Lagos\. Call \+2348030000142$/);
  assert.doesNotMatch(texts[0], /NOADDRESS/, 'no reply short code on this deployment, so no reply is offered');
  assert.equal(near.table('Shipment').get('s')!.dropoff.lat, 6.609);
  assert.equal((await addressChange(near.client(), near.table('Shipment').get('s'), KEY))?.state, 'MOVED');
  await assert.rejects(giveNewAddress(near.client(), near.table('Agreement').get('a'), near.table('Shipment').get('s'), place(6.6) as any, 'buyer', KEY), /ALREADY_CHANGED/, 'once per delivery');
  // The rider says no: back to the first address, and the buyer is told.
  await declineMove(near.client(), near.table('Shipment').get('s'), KEY, 'RIDER:x');
  assert.deepEqual([near.table('Shipment').get('s')!.dropoff.lat, near.table('Shipment').get('s')!.dropoff.address], [6.60, '3 Old Road, Yaba, Lagos']);
  assert.equal(await movedTo(near.client(), near.table('Shipment').get('s'), KEY), null);
  assert.ok(near.rows('Activity').some((x: any) => x.userId === 'buyer' && /can’t go to the new address/.test(x.heading)));

  // About 11 km away: the buyer pays first and the rider keeps to the first address until then.
  const far = setUp();
  const f = await giveNewAddress(far.client(), far.table('Agreement').get('a'), far.table('Shipment').get('s'), place(6.70) as any, 'buyer', KEY);
  assert.deepEqual([f.extra, f.pending, f.extraId], [1750, true, riderMoveId('s')]);
  assert.equal(far.table('Shipment').get('s')!.dropoff.lat, 6.60, 'still the first address');
  assert.equal((await addressChange(far.client(), far.table('Shipment').get('s'), KEY))?.state, 'PENDING');
  const fee = await currentExtra(far.client(), 's', riderMoveId('s'));
  assert.deepEqual([fee.senderId, fee.recipientId, fee.amount, fee.status], ['buyer', 'rider-1', 1750, 'AWAITING_FUNDING']);
  assert.equal(await currentExtra(far.client(), 's'), null, 'a second trip could still have its own extra');
  // Paid: the next read applies it.
  far.seed('Agreement', { ...far.table('Agreement').get(fee.id)!, status: 'FUNDED' });
  assert.equal((await movedTo(far.client(), far.table('Shipment').get('s'), KEY))?.address, '14 Allen Avenue, Ikeja, Lagos');
  assert.equal(far.table('Shipment').get('s')!.dropoff.lat, 6.70);
  // The rider says no after it was paid: it comes back to the buyer in full.
  await declineMove(far.client(), far.table('Shipment').get('s'), KEY, 'RIDER:x');
  assert.deepEqual([far.table('Agreement').get(fee.id)!.status, far.table('Agreement').get(fee.id)!.cancelReason], ['CANCELLED', 'TRIP_NOT_MADE']);

  // A rider the seller pays directly: a far change is agreed by phone.
  const direct = setUp();
  direct.seed('Shipment', { ...direct.table('Shipment').get('s')!, riderUserId: null });
  await assert.rejects(giveNewAddress(direct.client(), direct.table('Agreement').get('a'), direct.table('Shipment').get('s'), place(6.70) as any, 'buyer', KEY), /CALL_RIDER/);
});

test('a rider on SMS, USSD or WhatsApp can say no to a changed address with step 9 (SMS NOADDRESS)', async () => {
  const { giveNewAddress, moveOpen } = await import('../functions/shared/rider-new-address');
  const db = returning('OUT_FOR_DELIVERY');
  db.seed('Agreement', { id: 'a', status: 'IN_PROGRESS', activeShipmentId: 's', senderId: 'buyer', recipientId: 'seller', amount: 28500, deliveryFee: 3500, shortCode: 'K7P2QX', participants: ['buyer', 'seller'] });
  db.seed('Shipment', { ...db.table('Shipment').get('s')!, riderUserId: 'rider-1', dropoff: { name: 'Tunde', address: '3 Old Road, Yaba, Lagos', state: 'Lagos', lat: 6.60, lng: 3.35 } });
  const s = () => db.table('Shipment').get('s')!;
  assert.match(await quiet(() => applyRiderOp(db.client(), s(), '9', '', 'RIDER_SMS', KEY)), /hasn’t changed the address/);
  await giveNewAddress(db.client(), db.table('Agreement').get('a'), s(), { name: 'Tunde', address: '14 Allen Avenue, Ikeja, Lagos', state: 'Lagos', phone: '+2348030000142', lat: 6.609, lng: 3.35 } as any, 'buyer', KEY);
  assert.equal(await moveOpen(db.client(), 's'), true, 'USSD shows 9 while a change is open');
  assert.equal(await quiet(() => applyRiderOp(db.client(), s(), '9', '', 'RIDER_SMS', KEY)), 'Noted. Deliver to the first address.');
  assert.equal(s().dropoff.lat, 6.60);
  assert.equal(await moveOpen(db.client(), 's'), false);
  assert.ok(db.rows('DeliveryEvent').some((e: any) => e.source === 'RIDER_SMS' && /Rider can’t go to the new address/.test(e.note)));
});

test('a paid change is applied by the payout run and the rider texted the street, even if they never open the page', async () => {
  const { giveNewAddress } = await import('../functions/shared/rider-new-address');
  const { advanceRiderFees } = await import('../functions/shared/rider-payments');
  const db = returning('OUT_FOR_DELIVERY');
  db.seed('Agreement', { id: 'a', status: 'IN_PROGRESS', activeShipmentId: 's', senderId: 'buyer', recipientId: 'seller', amount: 28500, deliveryFee: 3500, shortCode: 'K7P2QX', participants: ['buyer', 'seller'] });
  db.seed('Shipment', { ...db.table('Shipment').get('s')!, riderUserId: 'rider-1', dropoff: { name: 'Tunde', state: 'Lagos', lat: 6.60, lng: 3.35 } });
  const f = await giveNewAddress(db.client(), db.table('Agreement').get('a'), db.table('Shipment').get('s'), { name: 'Tunde', address: '14 Allen Avenue, Ikeja, Lagos', state: 'Lagos', phone: '+2348030000142', lat: 6.70, lng: 3.35 } as any, 'buyer', KEY);
  db.seed('Agreement', { ...db.table('Agreement').get(f.extraId!)!, status: 'FUNDED' });
  const said: string[] = [];
  await quiet(() => advanceRiderFees(db.client(), KEY), said);
  assert.equal(db.table('Shipment').get('s')!.dropoff.lat, 6.70);
  assert.ok(said.some(l => /the buyer paid the extra\. Deliver to Tunde, 14 Allen Avenue/.test(l)), 'the rider is texted the new street');
});

test('after paying and before booking, the buyer changes the address once, in the same state; the seller prices it again', async () => {
  const { changeBeforeBooking } = await import('../functions/shared/paid-address-change');
  const { sealAddress, openAddress } = await import('../functions/shared/courier-quote');
  const db = new FakeDb();
  const first = { name: 'Tunde', address: '3 Old Road, Yaba, Lagos', state: 'Lagos', phone: '+2348030000142' };
  db.seed('Agreement', { id: 'a', status: 'FUNDED', senderId: 'buyer', recipientId: 'seller', amount: 28500, deliveryFee: 3500, deliveryFeeState: 'QUOTED', participants: ['buyer', 'seller'],
    deliveryDropoff: sealAddress(KEY, first as any), deliveryDropoffArea: 'Lagos' });
  const a = () => db.table('Agreement').get('a')!;
  const next = { name: 'Tunde', address: '14 Allen Avenue, Ikeja, Lagos', state: 'Lagos', phone: '+2348030000142' };
  await assert.rejects(changeBeforeBooking(db.client(), a(), null, { ...next, state: 'Ogun', address: '2 Abeokuta Road, Ogun' } as any, 'buyer', KEY), /OTHER_STATE/);
  const r = await changeBeforeBooking(db.client(), a(), null, next as any, 'buyer', KEY);
  assert.deepEqual([r.area, r.stage], ['Lagos', 'beforeBooking']);
  assert.equal(openAddress(KEY, a().deliveryDropoff)?.address, '14 Allen Avenue, Ikeja, Lagos');
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'seller' && /Get delivery prices again/.test(x.supportingText)));
  await assert.rejects(changeBeforeBooking(db.client(), a(), null, first as any, 'buyer', KEY), /ALREADY_CHANGED/, 'once');
  // Booked already: the change goes through the delivery itself.
  db.seed('HandoverCode', { id: 'a:paidaddr', hash: 'void' });
  await assert.rejects(changeBeforeBooking(db.client(), a(), { id: 's', method: 'RIDER', status: 'BOOKED' }, first as any, 'buyer', KEY), /USE_NEW_ADDRESS/);
  // A rider the buyer asked who hasn't accepted yet sees the new address.
  db.seed('Shipment', { id: 's', agreementId: 'a', method: 'RIDER', status: 'CREATED', orderedById: 'buyer', dropoff: { name: 'Tunde', address: '14 Allen Avenue', state: 'Lagos' } });
  await changeBeforeBooking(db.client(), a(), db.table('Shipment').get('s'), { ...next, address: '9 Awolowo Way, Ikeja, Lagos' } as any, 'buyer', KEY);
  assert.equal(db.table('Shipment').get('s')!.dropoff.address, '9 Awolowo Way, Ikeja, Lagos');
});

test('a rider’s steps still work when messaging isn’t set up (mock messaging in live payment mode, as on testing)', async () => {
  const before = { p: process.env.MESSAGING_PROVIDER, e: process.env.AMPLIFY_DATA_BUSINESS_ENV };
  process.env.MESSAGING_PROVIDER = 'mock'; process.env.AMPLIFY_DATA_BUSINESS_ENV = 'prod';
  try {
    const db = returning('OUT_FOR_DELIVERY');
    db.seed('Agreement', { id: 'a', status: 'IN_PROGRESS', activeShipmentId: 's', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'] });
    assert.match(await quiet(() => applyRiderOp(db.client(), db.table('Shipment').get('s'), '5', '', 'RIDER_WEB', KEY)), /The buyer has been told/);
    assert.ok(db.rows('DeliveryEvent').some((e: any) => e.type === 'AT_DOOR'));
  } finally {
    if (before.p === undefined) delete process.env.MESSAGING_PROVIDER; else process.env.MESSAGING_PROVIDER = before.p;
    if (before.e === undefined) delete process.env.AMPLIFY_DATA_BUSINESS_ENV; else process.env.AMPLIFY_DATA_BUSINESS_ENV = before.e;
  }
});
