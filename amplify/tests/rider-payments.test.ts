import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { hashPin } from '../functions/shared/pin';
import { riderWebAction, type RiderPayeeDeps } from '../functions/shared/rider-web';
import { advanceRiderFees, externalRiderId, riderFeeId } from '../functions/shared/rider-payments';

process.env.RIDER_GATEWAY_URL = 'https://rider.example/';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/delivery-action/handler');
const call = (action: string, payload: any = {}, sub = 'seller') =>
  Promise.resolve(handler({ identity: { sub }, arguments: { agreementId: 'a', action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})).then(r => JSON.parse(r as string));
const phone = '+2348035551234', rider = externalRiderId(phone);
const apply = async () => 'Recorded';
const deps = (accountName = 'Tunde Bakare'): RiderPayeeDeps => ({
  storeSelfie: async () => {}, bankName: async () => accountName, banks: async () => [{ code: '044', name: 'Access Bank' }], pepper: 'p'.repeat(32),
  verify: async () => ({ found: true, firstName: 'TUNDE', lastName: 'BAKARE', dob: '1990-04-15', faceMatchScore: 0.93, livenessScore: 0.97, ref: 'r1' }),
});
const selfie = Buffer.concat([Buffer.from([0xff, 0xd8]), Buffer.alloc(2000, 1)]).toString('base64');
const tokenOf = (link: string) => link.split('#')[1];

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', identityId: 'buyer-storage', phoneNumber: '+2348000000001' });
  db.seed('UserPin', { id: 'buyer', hash: hashPin('482913', ''), attempts: 0 });
  db.seed('User', { id: 'seller', identityId: 'seller-storage', phoneNumber: '+2348000000002' });
  db.seed('Agreement', { id: 'a', shortCode: 'CLR1', amount: 50000, currency: 'NGN', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], status: 'FUNDED', description: 'Phone' });
});

async function assignWithFee() {
  const out = await call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone, feeAmount: 2500, acceptFee: true });
  return { out, token: tokenOf(out.riderLink) };
}
async function riderAccepts(token: string, d = deps()) {
  return riderWebAction(db.client(), { riderToken: token, action: 'payee', acceptFee: true, bankCode: '044', accountNumber: '0123456789', idType: 'NIN', identifier: '12345678901', selfie }, apply, d);
}
function fund() {
  const fee = db.table('Agreement').get(riderFeeId(db.rows('Shipment')[0].id))!;
  db.seed('Agreement', { ...fee, status: 'FUNDED' });
}

test('a rider fee is a separate escrow from the item and pickup waits for it', async () => {
  const { out, token } = await assignWithFee();
  assert.equal(out.shipment.status, 'CREATED');
  assert.equal(out.riderPayment.amount, 2500);
  assert.equal(out.riderPayment.status, 'AWAITING_RECIPIENT');
  const fee = db.table('Agreement').get(out.riderPayment.id)!;
  assert.equal(fee.serviceKind, 'RIDER_DELIVERY');
  assert.equal(fee.senderId, 'seller');
  assert.equal(fee.recipientId, rider);
  assert.equal(db.table('Agreement').get('a')!.amount, 50000, 'item principal is untouched');
  const state = await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply, deps());
  assert.equal(state.canAct, false);
  assert.deepEqual({ amount: state.payment.amount, status: state.payment.status, needsIdentity: state.payment.needsIdentity }, { amount: 2500, status: 'AWAITING_RECIPIENT', needsIdentity: true });
  await assert.rejects(riderWebAction(db.client(), { riderToken: token, action: 'pickup' }, apply, deps()), /RIDER_FEE_UNPAID/);
  await assert.rejects(call('markPickedUp'), /RIDER_FEE_UNPAID/);
});

test('retrying the same assignment completes it; a different one is refused', async () => {
  const first = await assignWithFee();
  const again = await call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone, feeAmount: 2500, acceptFee: true });
  assert.equal(again.shipment.id, first.out.shipment.id);
  assert.equal(db.rows('Agreement').filter(a => a.serviceKind === 'RIDER_DELIVERY').length, 1);
  await assert.rejects(call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone, feeAmount: 9000, acceptFee: true }), /SHIPMENT_EXISTS/);
});

test('fee must be accepted explicitly and meet the minimum', async () => {
  await assert.rejects(call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone, feeAmount: 2500 }), /FEE_ACCEPTANCE_REQUIRED/);
  await assert.rejects(call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone, feeAmount: 50, acceptFee: true }), /FEE_ACCEPTANCE_REQUIRED/);
  assert.equal(db.rows('Shipment').length, 0);
});

test('an external rider verifies identity and own bank account on the link page, then waits for funding', async () => {
  const { token } = await assignWithFee();
  await assert.rejects(riderAccepts(token, deps('Someone Else')), /BANK_NAME_MISMATCH/);
  const ok = await riderAccepts(token);
  assert.equal(ok.ok, true);
  const fee = db.rows('Agreement').find(a => a.serviceKind === 'RIDER_DELIVERY')!;
  assert.equal(fee.status, 'AWAITING_FUNDING');
  assert.equal(fee.recipientAccountNumber, '0123456789');
  assert.equal(db.table('User').get(rider)!.accountType, 'EXTERNAL_RIDER');
  assert.equal(db.table('User').get(rider)!.kycTier, 'NIN');
  assert.equal(db.rows('PayoutDestination')[0].userId, rider);
  const state = await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply, deps());
  assert.equal(state.payment.bankLast4, '6789');
  assert.equal(state.canAct, false);
});

test('a malformed selfie is refused before any identity call', async () => {
  const { token } = await assignWithFee();
  let called = false;
  const d = { ...deps(), verify: async () => { called = true; return {} as any; } };
  await assert.rejects(riderWebAction(db.client(), { riderToken: token, action: 'payee', acceptFee: true, bankCode: '044', accountNumber: '0123456789', identifier: '12345678901', selfie: 'bm90IGEganBlZw==' }, apply, d), /INVALID_SELFIE/);
  assert.equal(called, false);
});

test('once funded, the shipment is booked and the rider can deliver; fee releases only after code confirmation', async () => {
  const { token } = await assignWithFee();
  await riderAccepts(token);
  fund();
  const state = await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply, deps());
  assert.equal(state.status, 'BOOKED');
  assert.equal(state.canAct, true);
  // RWA-Everyone: buyer and seller see "Rider's fee secured", recorded by Cleer, once however often the page is read.
  await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply, deps());
  assert.deepEqual(db.rows('DeliveryEvent').filter((e: any) => e.type === 'RIDER_FEE_SECURED').map((e: any) => e.source), ['SYSTEM']);
  const s = db.rows('Shipment')[0], feeId = riderFeeId(s.id);
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'IN_PROGRESS', activeShipmentId: s.id });
  await advanceRiderFees(db.client());
  assert.equal(db.table('Agreement').get(feeId)!.status, 'FUNDED', 'nothing released before delivery');
  db.seed('Shipment', { ...db.table('Shipment').get(s.id)!, status: 'DELIVERED' });
  db.seed('DeliveryEvent', { id: 'e1', shipmentId: s.id, agreementId: 'a', type: 'CODE_CONFIRMED', occurredAt: new Date().toISOString() });
  await advanceRiderFees(db.client());
  assert.equal(db.table('Agreement').get(feeId)!.status, 'PROCESSING_RELEASE');
  assert.ok(db.table('Agreement').get(feeId)!.releaseEligibleAt);
});

test('once the buyer’s code is accepted the rider is paid, even if the item is disputed or the seller’s payout is held', async () => {
  const { token } = await assignWithFee();
  await riderAccepts(token);
  fund();
  const s = db.rows('Shipment')[0], feeId = riderFeeId(s.id);
  db.seed('Shipment', { ...s, status: 'DELIVERED' });
  db.seed('DeliveryEvent', { id: 'e1', shipmentId: s.id, agreementId: 'a', type: 'CODE_CONFIRMED', occurredAt: new Date().toISOString() });
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'DISPUTED', payoutHold: true, payoutHoldReason: 'NAME_MISMATCH', activeShipmentId: s.id });
  await advanceRiderFees(db.client());
  assert.equal(db.table('Agreement').get(feeId)!.status, 'PROCESSING_RELEASE');
});

test('without the code, a disputed item keeps the rider fee held', async () => {
  const { token } = await assignWithFee();
  await riderAccepts(token);
  fund();
  const s = db.rows('Shipment')[0], feeId = riderFeeId(s.id);
  db.seed('Shipment', { ...s, status: 'CONFIRMED' });
  db.seed('DeliveryEvent', { id: 'e1', shipmentId: s.id, agreementId: 'a', type: 'BUYER_CONFIRMED', actorId: db.table('Agreement').get('a')!.senderId, occurredAt: new Date().toISOString() });
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'DISPUTED', activeShipmentId: s.id });
  await advanceRiderFees(db.client());
  assert.equal(db.table('Agreement').get(feeId)!.status, 'FUNDED');
});

test('without a Cleer fee the seller can still use a basic-phone rider, and the link is returned if SMS fails', async () => {
  const out = await call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone });
  assert.equal(out.shipment.status, 'BOOKED');
  assert.equal(out.riderPayment, null);
  assert.match(out.riderLink, /^https:\/\/rider\.example\/#/);
  assert.equal(db.rows('Agreement').filter(a => a.serviceKind === 'RIDER_DELIVERY').length, 0);
  assert.equal(db.rows('DeliveryEvent').some(e => e.type === 'RIDER_ASSIGNED' && !String(e.note).includes('5551234')), true);
  const shared = await call('shareRiderLink');
  assert.match(shared.riderLink, /^https:\/\/rider\.example\/#/);
});

test('the buyer cannot assign an unpaid rider on the seller’s behalf', async () => {
  await assert.rejects(call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone }, 'buyer'), /FORBIDDEN/);
});

test('cancelling before payment ends the fee; an expired fee no longer blocks cancelling the delivery', async () => {
  const { out } = await assignWithFee();
  db.seed('Agreement', { ...db.table('Agreement').get(out.riderPayment.id)!, status: 'CANCELLED' }); // swept after 48h
  await call('cancel', { reason: 'Rider never accepted' });
  assert.equal(db.rows('Shipment')[0].status, 'CANCELLED');
  assert.equal(db.table('Agreement').get('a')!.activeShipmentId, null);
  const again = await call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Ada', phone: '+2348035559999', feeAmount: 2000, acceptFee: true });
  assert.equal(again.shipment.status, 'CREATED', 'a new rider can be assigned');
});

test('a paid fee is returned to the payer when the delivery is cancelled before pickup', async () => {
  const { token } = await assignWithFee();
  await riderAccepts(token);
  fund();
  const feeId = riderFeeId(db.rows('Shipment')[0].id);
  await call('cancel', { reason: 'Changed plans' });
  const fee = db.table('Agreement').get(feeId)!;
  assert.equal(fee.status, 'CANCELLED');
  assert.equal(fee.cancelReason, 'MUTUAL', 'payer’s choice: refunded less the payment fee');
});

test('after pickup the payer cannot cancel the fee away', async () => {
  const { token } = await assignWithFee();
  await riderAccepts(token);
  fund();
  await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply, deps());
  db.seed('Shipment', { ...db.rows('Shipment')[0], status: 'PICKED_UP' });
  await assert.rejects(call('cancel', {}), /MUST_DISPUTE/);
});

test('the sweep refunds a paid fee when the item agreement is cancelled before pickup, and keeps it if the rider picked up', async () => {
  const { token } = await assignWithFee();
  await riderAccepts(token);
  fund();
  const s = db.rows('Shipment')[0], feeId = riderFeeId(s.id);
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'CANCELLED', activeShipmentId: s.id });
  db.seed('DeliveryEvent', { id: 'p1', shipmentId: s.id, agreementId: 'a', type: 'PICKED_UP', occurredAt: new Date().toISOString() });
  await advanceRiderFees(db.client());
  assert.equal(db.table('Agreement').get(feeId)!.status, 'FUNDED', 'rider worked: left for staff or a dispute');
  db.table('DeliveryEvent').delete('p1');
  await advanceRiderFees(db.client());
  assert.equal(db.table('Agreement').get(feeId)!.status, 'CANCELLED');
});

test('a rider whose delivery was confirmed is paid even if the item is later refunded to the buyer', async () => {
  const { token } = await assignWithFee();
  await riderAccepts(token);
  fund();
  const s = db.rows('Shipment')[0], feeId = riderFeeId(s.id);
  db.seed('Shipment', { ...s, status: 'DELIVERED' });
  db.seed('DeliveryEvent', { id: 'e1', shipmentId: s.id, agreementId: 'a', type: 'CODE_CONFIRMED', occurredAt: new Date().toISOString() });
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'CANCELLED', cancelReason: 'DISPUTE_BUYER', activeShipmentId: s.id });
  await advanceRiderFees(db.client());
  assert.equal(db.table('Agreement').get(feeId)!.status, 'PROCESSING_RELEASE');
});

test('the buyer can confirm receipt even if the seller never paid the rider fee', async () => {
  await assignWithFee();
  await call('buyerConfirm', { pin: '482913' }, 'buyer');
  assert.equal(db.rows('Shipment')[0].status, 'CONFIRMED');
});

test('a delivery issue keeps an existing risk hold reason', async () => {
  await call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone });
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, autoReleaseBlocked: true, autoReleaseBlockReason: 'RISK_REVIEW' });
  await call('reportIssue', { note: 'Late' }, 'buyer');
  assert.equal(db.table('Agreement').get('a')!.autoReleaseBlockReason, 'RISK_REVIEW');
});

test('rider bank cannot be created if the first-payout cooling hold fails', async()=>{
 const {token}=await assignWithFee();
 const base=db.client();
 const client={...base,models:new Proxy({}, {get:(_target,name:string)=>{
  const model=(base.models as any)[name];
  return name==='User'?{...model,update:async(input:any)=>input.firstPayoutHoldUntil?{errors:[{message:'write failed'}]}:model.update(input)}:model;
 }})};
 await assert.rejects(riderWebAction(client,{riderToken:token,action:'payee',acceptFee:true,bankCode:'044',accountNumber:'0123456789',identifier:'12345678901',selfie},apply,deps()),/BANK_SAVE_FAILED/);
 assert.equal(db.rows('PayoutDestination').length,0);
 assert.equal(db.rows('Agreement').find(a=>a.serviceKind==='RIDER_DELIVERY')!.status,'AWAITING_RECIPIENT');
});

test('verified registered rider is selected by phone without an internal account id',async()=>{
 db.seed('User',{id:'registered-rider',phoneNumber:phone,isPhoneVerified:true,kycTier:'NIN',accountStatus:'ACTIVE'});
 const {out}=await assignWithFee();
 assert.equal(out.shipment.riderUserId,'registered-rider');
 assert.equal(db.table('Agreement').get(out.riderPayment.id)!.recipientId,'registered-rider');
});

test('a rider who brought an undeliverable parcel back to the seller is paid for the trip', async () => {
  const { token } = await assignWithFee();
  await riderAccepts(token);
  fund();
  const s = db.rows('Shipment')[0], feeId = riderFeeId(s.id);
  db.seed('Shipment', { ...s, status: 'RETURNED' });
  db.seed('DeliveryEvent', { id: 'e1', shipmentId: s.id, agreementId: 'a', type: 'PICKED_UP', occurredAt: new Date().toISOString() });
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, autoReleaseBlocked: true, autoReleaseBlockReason: 'DELIVERY_FAILED', activeShipmentId: s.id });
  await advanceRiderFees(db.client());
  assert.equal(db.table('Agreement').get(feeId)!.status, 'PROCESSING_RELEASE');
});

test('the rider accepts with one tap, picks up once paid, and adds ID and bank only after delivery; the fee waits for it', async () => {
  const sms: string[] = [];
  const log = console.log; console.log = (...args: any[]) => { if (args[0] === '[SMS mock]') sms.push(String(args[2])); };
  try {
    const { token } = await assignWithFee();
    // No ID, no bank: just accept.
    await riderWebAction(db.client(), { riderToken: token, action: 'acceptFee', acceptFee: true }, apply, deps());
    const s = db.rows('Shipment')[0], feeId = riderFeeId(s.id);
    assert.equal(db.table('Agreement').get(feeId)!.status, 'AWAITING_FUNDING');
    assert.equal(db.table('Agreement').get(feeId)!.recipientAccountNumber, 'PENDING');
    fund();
    const booked = await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply, deps());
    assert.equal(booked.status, 'BOOKED', 'pickup unlocked without any ID or bank');
    assert.equal(booked.payment.bankDue, false, 'the bank is not asked before delivery');
    // Delivered with the buyer's code: the fee is earned but waits for the rider's bank; the rider is texted a link.
    db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'IN_PROGRESS', activeShipmentId: s.id });
    db.seed('Shipment', { ...db.table('Shipment').get(s.id)!, status: 'DELIVERED' });
    db.seed('DeliveryEvent', { id: 'e1', shipmentId: s.id, agreementId: 'a', type: 'CODE_CONFIRMED', occurredAt: new Date().toISOString() });
    await advanceRiderFees(db.client());
    await advanceRiderFees(db.client());
    assert.equal(db.table('Agreement').get(feeId)!.status, 'READY_FOR_RELEASE', 'not paid out without a bank');
    assert.equal(sms.filter(t => /Add your bank/.test(t)).length, 1, 'one reminder, not one per sweep');
    const seller = await call('get', {}, 'seller');
    assert.equal(seller.riderPayment.waitingForRiderBank, true);
    assert.equal(JSON.stringify(seller.riderPayment).includes('0123456789'), false);
    // Even after the item deal closes, the rider can still add the bank on the page.
    db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'RELEASED' });
    const done = await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply, deps());
    assert.equal(done.payment.bankDue, true);
    await riderAccepts(token);
    assert.equal(db.table('Agreement').get(feeId)!.recipientAccountNumber, '0123456789');
    await advanceRiderFees(db.client());
    assert.equal(db.table('Agreement').get(feeId)!.status, 'PROCESSING_RELEASE');
    // The account is set once; a second one can't re-point the fee.
    await assert.rejects(riderWebAction(db.client(), { riderToken: token, action: 'payee', bankCode: '058', accountNumber: '0000000001', idType: 'NIN', identifier: '12345678901', selfie }, apply, deps()), /PAYEE_LOCKED|NOT_ACTIVE/);
  } finally { console.log = log; }
});

test('a fee waiting for the rider’s bank is not swept into payout by the general auto-release, and one already stuck there is freed by the bank', async () => {
  const { runAutoRelease } = await import('../functions/evaluate-deadlines/auto-release');
  const { token } = await assignWithFee();
  await riderWebAction(db.client(), { riderToken: token, action: 'acceptFee', acceptFee: true }, apply, deps());
  fund();
  const s = db.rows('Shipment')[0], feeId = riderFeeId(s.id);
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'IN_PROGRESS', activeShipmentId: s.id });
  db.seed('Shipment', { ...db.table('Shipment').get(s.id)!, status: 'DELIVERED' });
  db.seed('DeliveryEvent', { id: 'e1', shipmentId: s.id, agreementId: 'a', type: 'CODE_CONFIRMED', occurredAt: new Date().toISOString() });
  await advanceRiderFees(db.client());
  assert.equal(db.table('Agreement').get(feeId)!.status, 'READY_FOR_RELEASE');
  // The general sweep sees a deal whose release time has passed. It must leave a rider fee to its own sweep.
  await runAutoRelease(db.client(), async () => null);
  assert.equal(db.table('Agreement').get(feeId)!.status, 'READY_FOR_RELEASE', 'still waiting for the bank');
  // A fee that reached payout with no account (as on testing, 8 Dec 2026) sits on hold. The bank frees it.
  db.seed('Agreement', { ...db.table('Agreement').get(feeId)!, status: 'PROCESSING_RELEASE', payoutHold: true, payoutHoldReason: 'PAYOUT_FAILED' });
  const page = await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply, deps());
  assert.equal(page.payment.bankDue, true, 'the rider is still asked for a bank');
  await riderAccepts(token);
  const freed = db.table('Agreement').get(feeId)!;
  assert.equal(freed.recipientAccountNumber, '0123456789');
  assert.equal(freed.payoutHold, false);
  assert.equal(freed.status, 'PROCESSING_RELEASE');
});

test('a bank does not free a rider fee held for another reason', async () => {
  const { token } = await assignWithFee();
  await riderWebAction(db.client(), { riderToken: token, action: 'acceptFee', acceptFee: true }, apply, deps());
  fund();
  const s = db.rows('Shipment')[0], feeId = riderFeeId(s.id);
  db.seed('Shipment', { ...db.table('Shipment').get(s.id)!, status: 'DELIVERED' });
  db.seed('Agreement', { ...db.table('Agreement').get(feeId)!, status: 'PROCESSING_RELEASE', payoutHold: true, payoutHoldReason: 'CHARGEBACK' });
  await riderAccepts(token);
  assert.equal(db.table('Agreement').get(feeId)!.payoutHold, true);
});

test('a rider who never adds a bank is reminded at 3 and 14 days and staff are asked at 30; the fee is never returned for it', async () => {
  const { chaseRiderBank } = await import('../functions/shared/rider-payments');
  db.seed('Shipment', { id: 's9', agreementId: 'a', method: 'RIDER', status: 'DELIVERED', riderPhone: phone, riderRef: 'K7P2QX' });
  const day = 86_400_000, start = Date.now() - 31 * day;
  db.seed('Agreement', { id: 'f9', serviceKind: 'RIDER_DELIVERY', status: 'READY_FOR_RELEASE', amount: 1500, deliveryShipmentId: 's9', recipientId: rider, recipientAccountNumber: 'PENDING', releaseEligibleAt: new Date(start).toISOString() });
  await chaseRiderBank(db.client(), db.table('Agreement').get('f9'), start + 31 * day);
  const f = db.table('Agreement').get('f9')!;
  assert.deepEqual([...f.remindersSent].sort(), ['RIDER_BANK_0', 'RIDER_BANK_14', 'RIDER_BANK_3', 'RIDER_BANK_STAFF']);
  assert.equal(f.status, 'READY_FOR_RELEASE');
  assert.equal(db.rows('ExceptionCase').length, 1);
  await chaseRiderBank(db.client(), f, start + 32 * day);
  assert.equal(db.rows('ExceptionCase').length, 1, 'staff asked once');
});

test('a rider drop-off with extra fields (phone, postcode…) is cut down to what is stored instead of failing', async () => {
  const out = await call('assignRider', { name: 'Ada', phone: '+2348035557777', phoneType: 'SMART', dropoff: { name: 'Tolu', address: '5 Bode Thomas St', state: 'Lagos', phone: '+2348000000001', postcode: '101283', lat: 6.5 } });
  assert.deepEqual(db.table('Shipment').get(out.shipment.id)!.dropoff, { name: 'Tolu', address: '5 Bode Thomas St', state: 'Lagos', lat: 6.5 });
});

test('a fee the rider accepted with one tap can be paid in before the rider has a bank or an account', async () => {
  const { assertPayable } = await import('../functions/shared/payment-eligibility');
  const { updateVolume } = await import('../functions/shared/volume-reservations');
  const { token } = await assignWithFee();
  const feeId = riderFeeId(db.rows('Shipment')[0].id);
  // Not yet accepted by the rider: the payer cannot pay.
  await assert.rejects(assertPayable(db.client(), db.table('Agreement').get(feeId), 'seller'), /NOT_PAYABLE|NOT_ACCEPTED/);
  await riderWebAction(db.client(), { riderToken: token, action: 'acceptFee', acceptFee: true }, apply, deps());
  const fee = db.table('Agreement').get(feeId)!;
  assert.equal(fee.recipientAccountNumber, 'PENDING');
  assert.equal(db.table('User').get(rider), undefined);
  await assertPayable(db.client(), fee, 'seller');
  assert.equal(db.table('User').get('seller')!.reservedVolume, 2500);
  // Paid: the payer's limit counts it once; the rider, with no account yet, is skipped and nothing fails.
  await updateVolume({ ...fee, status: 'FUNDED' } as any, 'count', db.client().volumeStore);
  assert.deepEqual([db.table('User').get('seller')!.lifetimeVolume, db.table('User').get('seller')!.reservedVolume], [2500, 0]);
  // The rider cannot be paid by anyone else, and an ordinary deal still needs the seller's bank and both accounts.
  await assert.rejects(assertPayable(db.client(), fee, 'buyer'), /NOT_FOUND|FORBIDDEN/);
  const ordinary = { id: 'o', amount: 2000, currency: 'NGN', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], status: 'AWAITING_FUNDING', acceptedAt: new Date().toISOString(), recipientAccountNumber: 'PENDING', recipientBankCode: 'PENDING' };
  await assert.rejects(assertPayable(db.client(), ordinary, 'buyer'), /NOT_ACCEPTED/);
  await assert.rejects(updateVolume({ ...ordinary, recipientId: 'rider-ghost' } as any, 'reserve', db.client().volumeStore), /USER_NOT_FOUND/);
});

// ---- The seller's own rider paid from delivery money the buyer already paid (owner, 8 Dec 2026) ----
// The buyer paid ₦50,000 for the item and ₦3,000 for a courier that was never booked.
function buyerPaidDelivery() {
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, amount: 53000, deliveryFee: 3000, deliveryFeeState: 'QUOTED', deliveryMethod: 'COURIER', deliveryChoice: 'COURIER' });
}
const assignFromHeld = (feeAmount: number) => call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone, feeAmount, acceptFee: true });

test('held delivery money: the seller’s rider is paid from it, never more than it, and the seller has nothing to pay', async () => {
  const { assertPayable } = await import('../functions/shared/payment-eligibility');
  buyerPaidDelivery();
  await assert.rejects(assignFromHeld(3500), /RIDER_FEE_OVER_HELD/);
  assert.equal(db.rows('Agreement').length, 1, 'no fee is made for an amount the buyer did not pay');
  const out = await assignFromHeld(2500);
  assert.equal(out.riderPayment.fromHeld, true);
  const feeId = out.riderPayment.id, token = tokenOf(out.riderLink);
  assert.equal(db.table('Agreement').get(feeId)!.riderFeeSource, 'HELD_DELIVERY');
  const told: any = db.rows('Activity').find((x: any) => x.userId === 'buyer' && x.heading === 'Rider assigned');
  assert.match(told.supportingText, /fee comes from the .* you paid for delivery, and .*500.* comes back to you/);
  // The rider accepts with one tap: nothing to pay in, so the job is secured at once and can be collected.
  await riderWebAction(db.client(), { riderToken: token, action: 'acceptFee', acceptFee: true }, apply, deps());
  assert.equal(db.table('Agreement').get(feeId)!.status, 'FUNDED');
  await assert.rejects(assertPayable(db.client(), db.table('Agreement').get(feeId), 'seller'), /NOT_PAYABLE/);
  const state = await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply, deps());
  assert.equal(state.status, 'BOOKED');
  // Nothing is spent until the rider collects: the deal still holds all ₦3,000.
  let a = db.table('Agreement').get('a')!;
  assert.deepEqual([a.deliveryFeeState, a.deliveryBookedPrice ?? null, a.deliveryRiderFeeId ?? null], ['QUOTED', null, null]);
  db.seed('Agreement', { ...a, activeShipmentId: db.rows('Shipment')[0].id });
  await call('markPickedUp');
  a = db.table('Agreement').get('a')!;
  assert.deepEqual([a.deliveryFeeState, a.deliveryBookedPrice, a.deliveryRiderFeeId, a.amount], ['BOOKED', 2500, feeId, 53000]);
  // The rest (₦500) is what goes back to the buyer when the deal releases.
  const { deliveryFeeOf, deliverySpentOf } = await import('../functions/shared/rules');
  assert.equal(deliveryFeeOf(a) - deliverySpentOf(a), 500);
});

test('held delivery money: a rider cancelled before pickup costs nobody anything', async () => {
  buyerPaidDelivery();
  const out = await assignFromHeld(2500);
  await riderWebAction(db.client(), { riderToken: tokenOf(out.riderLink), action: 'acceptFee', acceptFee: true }, apply, deps());
  await riderWebAction(db.client(), { riderToken: tokenOf(out.riderLink), action: 'get' }, apply, deps());
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, activeShipmentId: db.rows('Shipment')[0].id });
  await call('cancel', {}, 'seller');
  assert.equal(db.table('Agreement').get(out.riderPayment.id)!.status, 'CANCELLED');
  assert.equal(db.rows('Refund').length, 0, 'nobody paid into the fee, so nothing is refunded from it');
  const a = db.table('Agreement').get('a')!;
  assert.deepEqual([a.deliveryFeeState, a.deliveryBookedPrice ?? null, a.deliveryRiderFeeId ?? null], ['QUOTED', null, null]);
});

test('held delivery money: if it is gone before the rider collects, the pickup is refused', async () => {
  buyerPaidDelivery();
  const out = await assignFromHeld(2500);
  await riderWebAction(db.client(), { riderToken: tokenOf(out.riderLink), action: 'acceptFee', acceptFee: true }, apply, deps());
  await riderWebAction(db.client(), { riderToken: tokenOf(out.riderLink), action: 'get' }, apply, deps());
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, activeShipmentId: db.rows('Shipment')[0].id, deliveryFeeState: 'RETURNED' });
  await assert.rejects(call('markPickedUp'), /RIDER_FEE_UNPAID/);
  assert.equal(db.rows('Shipment')[0].status, 'BOOKED');
});

test('held delivery money: only the seller’s own rider uses it; a buyer’s rider and an unpaid deal do not', async () => {
  buyerPaidDelivery();
  const byBuyer = await call('assignRider', { name: 'Musa', phone, feeAmount: 2500, acceptFee: true }, 'buyer');
  assert.equal(byBuyer.riderPayment.fromHeld, false);
  assert.equal(db.table('Agreement').get(byBuyer.riderPayment.id)!.riderFeeSource ?? null, null);
});
