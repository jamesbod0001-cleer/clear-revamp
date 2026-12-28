import test, {beforeEach} from 'node:test';
import assert from 'node:assert/strict';
import {FakeDb} from '../test-support/fake-backend';
import { hashPin } from '../functions/shared/pin';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const {handler} = await import('../functions/delivery-action/handler');
const call = (action:string,payload:any={},sub='buyer') => Promise.resolve(handler({identity:{sub},arguments:{agreementId:'a',action,payload:JSON.stringify(payload)}} as any,{} as any,()=>{}));
beforeEach(()=>{
 db.tables.clear();
 db.seed('User',{id:'buyer',identityId:'buyer-storage'});
 db.seed('UserPin',{id:'buyer',hash:hashPin('482913',''),attempts:0});
 db.seed('User',{id:'seller',identityId:'seller-storage'});
 db.seed('Agreement',{id:'a',senderId:'buyer',recipientId:'seller',participants:['buyer','seller'],status:'IN_PROGRESS',activeShipmentId:'s',autoReleaseBlocked:true,autoReleaseBlockReason:'DELIVERY_ISSUE'});
 db.seed('Shipment',{id:'s',agreementId:'a',method:'RIDER',status:'DELIVERED',participants:['buyer','seller']});
});
test('buyer receipt preserves a release hold and seller cannot confirm for buyer',async()=>{
 await assert.rejects(call('buyerConfirm',{},'seller'),/FORBIDDEN/);
 await call('buyerConfirm',{pin:'482913'});
 assert.equal(db.table('Agreement').get('a')!.autoReleaseBlocked,true);
 assert.equal(db.table('Agreement').get('a')!.autoReleaseBlockReason,'DELIVERY_ISSUE');
 assert.equal(db.table('Shipment').get('s')!.status,'CONFIRMED');
});
test('"I received it" sends the money only with the buyer’s PIN, like any release',async()=>{
 await assert.rejects(call('buyerConfirm',{}),/PIN_REQUIRED/);
 await assert.rejects(call('buyerConfirm',{pin:'111111'}),/PIN/);
 assert.equal(db.table('Shipment').get('s')!.status,'DELIVERED','a refused confirmation changes nothing');
 assert.equal(db.table('Agreement').get('a')!.status,'IN_PROGRESS');
 await call('buyerConfirm',{pin:'482913'});
 assert.equal(db.table('Shipment').get('s')!.status,'CONFIRMED');
});
test('cross-account proof and malformed arrays are refused before delivery writes',async()=>{
 for (const photoKeys of [['deliveries/seller-storage/a/proof.jpg'],{}]) {
  await assert.rejects(call('buyerConfirm',{photoKeys,pin:'482913'}),/INVALID_MEDIA_KEY/);
  assert.equal(db.table('Shipment').get('s')!.status,'DELIVERED');
 }
});
test('duplicate courier booking stops before contacting a provider',async()=>{
 await assert.rejects(call('bookCourier',{provider:'unknown',quoteId:'q'},'seller'),/SHIPMENT_EXISTS/);
});

test('concurrent wrong handover guesses cannot lose attempts, including legacy shipments',async()=>{
 const {checkHandoverCode}=await import('../functions/shared/handover-code');
 const {sha256}=await import('../functions/shared/proof-chain');
 const shipment={id:'legacy',handoverCodeHash:sha256('123456')};
 await Promise.all(Array.from({length:12},()=>checkHandoverCode(db.client(),shipment,'000000','key')));
 assert.equal(db.table('HandoverCode').get('legacy')!.attempts,5);
 assert.equal(await checkHandoverCode(db.client(),shipment,'123456','key'),'LOCKED');
});

test('overseas tracking links to the carrier and cannot release funds without the buyer', async () => {
  const { runAutoRelease } = await import('../functions/evaluate-deadlines/auto-release');
  db.seed('Agreement', { ...db.rows('Agreement')[0], activeShipmentId: null,
    autoReleaseBlocked: false, autoReleaseBlockReason: null, status: 'FUNDED',
    disbursementType: 'ONE_TIME', category: 'physical_goods' });
  const details = { carrier: 'DHL', destinationCountry: 'GB', trackingNumber: '1234 567890' };
  await assert.rejects(call('attachInternationalTracking', details), /FORBIDDEN/);
  const payload = JSON.parse(await call('attachInternationalTracking', { ...details, trackingUrl: 'https://wrong.example' }, 'seller') as string);
  assert.equal(payload.shipment.externalTracking, true);
  assert.equal(payload.shipment.destinationCountry, 'GB');
  assert.equal(new URL(payload.shipment.trackingUrl).hostname, 'www.dhl.com');
  assert.equal(new URL(payload.shipment.trackingUrl).searchParams.get('tracking-id'), '1234567890');
  assert.equal(db.rows('HandoverCode').length, 0);
  assert.equal(db.rows('Agreement')[0].status, 'IN_PROGRESS');

  await assert.rejects(call('confirmCode', { code: '123456' }, 'seller'), /EXTERNAL_SHIPMENT/);
  await assert.rejects(call('resendCode'), /EXTERNAL_SHIPMENT/);
  await assert.rejects(call('cancel', {}, 'seller'), /EXTERNAL_SHIPMENT/);
  await runAutoRelease(db.client());
  assert.equal(db.rows('Agreement')[0].status, 'IN_PROGRESS');

  await call('buyerConfirm',{pin:'482913'});
  await runAutoRelease(db.client());
  assert.equal(db.rows('Agreement')[0].status, 'PROCESSING_RELEASE');
  assert.equal(db.rows('Shipment').find(r => r.id === payload.shipment.id)?.status, 'CONFIRMED');
});

test('Alerts-Map: a packing photo sent with overseas tracking tells the buyer once, by the seller\'s name', async () => {
  db.seed('User', { id: 'seller', identityId: 'seller-storage', firstName: 'Adaeze' });
  db.seed('Agreement', { ...db.rows('Agreement')[0], activeShipmentId: null, autoReleaseBlocked: false, autoReleaseBlockReason: null,
    status: 'FUNDED', disbursementType: 'ONE_TIME', category: 'physical_goods' });
  await call('attachInternationalTracking', { carrier: 'DHL', destinationCountry: 'GB', trackingNumber: '1234567890', packingPhotoKeys: ['deliveries/seller-storage/a/p.jpg'] }, 'seller');
  const told = db.rows('Activity').filter(r => r.userId === 'buyer');
  assert.equal(told.length, 1, 'one alert, not one for the photo and another for the tracking');
  assert.equal(told[0].heading, 'Adaeze sent a packing photo');
  assert.match(told[0].supportingText, /^Check it matches what you agreed\. Adaeze also added DHL tracking/);
  assert.equal(told[0].entityId, 'a');
  assert.ok(db.rows('DeliveryEvent').some(e => e.type === 'PACKING_PHOTO'));
});

test('abroad alert wording: no photo keeps the tracking notice; no name falls back to "The seller"', async () => {
  const { abroadShippedAlert } = await import('../functions/shared/abroad-alerts');
  assert.equal(abroadShippedAlert({ carrier: 'UPS', photos: 0 }).heading, 'Overseas tracking added');
  assert.equal(abroadShippedAlert({ sellerFirstName: '  ', carrier: 'UPS', photos: 2 }).heading, 'The seller sent a packing photo');
});

test('overseas tracking rejects unknown couriers, URLs as tracking numbers and Nigerian destinations', async () => {
  const { internationalTracking } = await import('../functions/shared/international-tracking');
  const details = { carrier: 'DHL', destinationCountry: 'CA', trackingNumber: '1234567890' };
  assert.throws(() => internationalTracking({ ...details, carrier: '__proto__' }), /INVALID_COURIER/);
  assert.throws(() => internationalTracking({ ...details, trackingNumber: 'https://www.dhl.com' }), /INVALID_TRACKING_NUMBER/);
  assert.throws(() => internationalTracking({ ...details, destinationCountry: 'NG' }), /INVALID_DESTINATION/);
});

test('a domestic waybill records seller evidence without accepting an arbitrary tracking link', async () => {
  db.seed('Agreement', { ...db.rows('Agreement')[0], activeShipmentId: null,
    autoReleaseBlocked: false, status: 'FUNDED', disbursementType: 'ONE_TIME', category: 'physical_goods' });
  const details = { carrier: 'GIG Logistics', trackingNumber: 'GIG-12345', trackingUrl: 'https://wrong.example' };
  await assert.rejects(call('attachDomesticTracking', details), /FORBIDDEN/);
  const result = JSON.parse(await call('attachDomesticTracking', details, 'seller') as string);
  assert.equal(result.shipment.destinationCountry, 'NG');
  assert.equal(result.shipment.waybillNumber, 'GIG-12345');
  assert.equal(result.shipment.trackingUrl, undefined);
  assert.equal(db.rows('Agreement')[0].status, 'IN_PROGRESS');
  assert.equal(db.rows('DeliveryEvent')[0].source, 'SELLER_APP');
});

test('only the buyer can add one day to an active inspection backed by a delivery code', async () => {
  const releaseEligibleAt = new Date(Date.now() + 3_600_000).toISOString();
  db.seed('Agreement', { ...db.rows('Agreement')[0], autoReleaseBlocked: false,
    status: 'READY_FOR_RELEASE', disbursementType: 'ONE_TIME', category: 'physical_goods', releaseEligibleAt });
  db.seed('DeliveryEvent', { id: 'proof', shipmentId: 's', type: 'CODE_CONFIRMED' });
  await assert.rejects(call('extendInspection', {}, 'seller'), /FORBIDDEN/);
  const outcomes = await Promise.allSettled([call('extendInspection'), call('extendInspection')]);
  assert.equal(outcomes.filter(result => result.status === 'fulfilled').length, 1);
  assert.equal(Date.parse(db.rows('Agreement')[0].releaseEligibleAt) - Date.parse(releaseEligibleAt), 86_400_000);
  assert.equal(db.rows('Activity').filter(row => row.userId === 'seller').length, 1);
});

test('delivery codes expire after 72 hours and a timed, reported lock prevents further guesses', async () => {
  const { checkHandoverCode, setHandoverCode, handoverExpiry } = await import('../functions/shared/handover-code');
  const { hashHandoverCode } = await import('../functions/shared/proof-chain');
  const now = Date.now();
  const shipment = { id: 'timed-code', agreementId: 'a' };
  assert.notEqual(hashHandoverCode('123456', 'key'), hashHandoverCode('123456', 'key'));
  await setHandoverCode(db.client(), shipment.id, '123456', 'key', handoverExpiry(now));
  for (let n = 0; n < 5; n++) assert.equal(await checkHandoverCode(db.client(), shipment, '999999', 'key', now), 'WRONG');
  assert.equal(await checkHandoverCode(db.client(), shipment, '123456', 'key', now + 29 * 60_000), 'LOCKED');
  assert.equal(db.rows('ExceptionCase').length, 1);
  await assert.rejects(setHandoverCode(db.client(), shipment.id, '111111', 'key'), /CODE_LOCKED/);
  assert.equal(await checkHandoverCode(db.client(), shipment, '123456', 'key', now + 30 * 60_000), 'OK');
  assert.equal(await checkHandoverCode(db.client(), shipment, '123456', 'key', Date.parse(handoverExpiry(now))), 'EXPIRED');
});

test('shipping staff act as the seller on shop orders only; the buyer’s steps and other staff stay out',async()=>{
 db.seed('User',{id:'sam',identityId:'sam-storage'});
 db.seed('Listing',{id:'l1',ownerId:'seller',storefrontId:'shop'});
 db.seed('StoreStaff',{id:'st',storefrontId:'shop',ownerId:'seller',staffUserId:'sam',role:'SHIPPING',status:'ACTIVE'});
 await assert.rejects(call('get',{},'sam'),/NOT_FOUND/,'not a shop order');
 db.seed('Agreement',{...db.table('Agreement').get('a'),storefrontListingId:'l1'});
 assert.ok(await call('get',{},'sam'));
 await assert.rejects(call('buyerConfirm',{},'sam'),/Only the shop owner can do this/,'staff never take the buyer’s steps, and are told so plainly');
 await assert.rejects(call('cancel',{},'sam'),/Only the shop owner can do this/,'or cancel');
 // Managers mark orders as sent too (Biz-Staff: "Manager · Packer").
 db.seed('StoreStaff',{id:'st',storefrontId:'shop',ownerId:'seller',staffUserId:'sam',role:'LISTINGS',status:'ACTIVE'});
 assert.ok(await call('get',{},'sam'),'a Manager can send the order');
 db.seed('StoreStaff',{id:'st',storefrontId:'shop',ownerId:'seller',staffUserId:'sam',role:'LISTINGS',status:'REMOVED'});
 await assert.rejects(call('get',{},'sam'),/no longer on this shop’s team/);
});
