import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// Shop staff with the Shipping role send riders for the shop: they use the shop's pickup, pay riders directly (never
// with the owner's money), fix the pickup, record a parcel brought back, and are told plainly when they can't act.

process.env.RIDER_GATEWAY_URL = 'https://rider.example/';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/delivery-action/handler');
const call = (action: string, payload: any = {}, sub = 'kemi') =>
  Promise.resolve(handler({ identity: { sub }, arguments: { agreementId: 'a', action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})).then(r => JSON.parse(r as string));
const shopPickup = { name: 'Tunde Gadgets', address: '12 Allen Avenue, Ikeja', state: 'Lagos', phone: '+2348012345678' };

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', firstName: 'Tolu', phoneNumber: '+2348000000001' });
  db.seed('User', { id: 'owner', firstName: 'Tunde', phoneNumber: '+2348000000002', courierPickup: JSON.stringify({ address: 'Owner home, Lekki', state: 'Lagos' }) });
  db.seed('User', { id: 'kemi', firstName: 'Kemi', phoneNumber: '+2348000000003', courierPickup: JSON.stringify({ address: 'Kemi’s own flat, Yaba', state: 'Lagos' }) });
  db.seed('Storefront', { id: 'shop', ownerId: 'owner', name: 'Tunde Gadgets', status: 'LIVE', pickupPlace: JSON.stringify(shopPickup), courierReady: true });
  db.seed('Listing', { id: 'l1', storefrontId: 'shop', ownerId: 'owner', title: 'Phone', price: 50000, category: 'physical_goods', active: true });
  db.seed('StoreStaff', { id: 'st1', storefrontId: 'shop', ownerId: 'owner', staffUserId: 'kemi', role: 'SHIPPING', status: 'ACTIVE' });
  db.seed('Agreement', { id: 'a', shortCode: 'CLR1', amount: 50000, currency: 'NGN', senderId: 'buyer', recipientId: 'owner', participants: ['buyer', 'owner'], status: 'FUNDED', description: 'Phone', storefrontListingId: 'l1' });
});

test('staff are given the shop’s pickup, not their own, and the owner sees none of it', async () => {
  assert.equal((await call('get')).shopPickup, '12 Allen Avenue, Ikeja');
  assert.equal((await call('get', {}, 'owner')).shopPickup, undefined);
});

test('staff send a rider paid directly; paying through Cleer is the owner’s choice', async () => {
  await assert.rejects(call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone: '08035551234', phoneType: 'SMART', feeAmount: 2500, acceptFee: true, pickup: { address: '12 Allen Avenue, Ikeja' } }),
    /Only the shop owner can pay a rider through Cleer/);
  assert.equal(db.rows('Agreement').length, 1, 'no fee deal is made for the owner to pay');
  await call('assignRider', { dropoff: { address: '5 Bode Thomas Street, Surulere', state: 'Lagos' }, name: 'Musa', phone: '08035551234', phoneType: 'SMART', pickup: { address: '12 Allen Avenue, Ikeja' } });
  assert.equal(db.rows('Shipment')[0].status, 'BOOKED');
  // They correct the pickup before collection, and record a parcel brought back.
  assert.ok((await call('get')).actions.includes('setRiderPickup'));
  await call('setRiderPickup', { pickup: { address: 'Shop 4, Computer Village' } });
  assert.equal(db.rows('Shipment')[0].pickup.address, 'Shop 4, Computer Village');
  db.seed('Shipment', { ...db.rows('Shipment')[0], status: 'RETURNING' });
  assert.ok((await call('get')).actions.includes('itemReturned'));
  await call('itemReturned', { photoKeys: [] });
  assert.equal(db.rows('Shipment')[0].status, 'RETURNED');
});

test('owner-only steps, a changed role and a removed member each get a plain answer', async () => {
  await assert.rejects(call('requestSellerPayment', {}), /Only the shop owner can do this/);
  db.seed('StoreStaff', { ...db.table('StoreStaff').get('st1')!, role: 'LISTINGS' });
  await assert.rejects(call('get'), /You don’t have access to this as staff/);
  db.seed('StoreStaff', { ...db.table('StoreStaff').get('st1')!, role: 'SHIPPING', status: 'REMOVED' });
  await assert.rejects(call('get'), /You’re no longer on this shop’s team/);
  // Anyone else learns nothing about the order.
  db.seed('User', { id: 'stranger', firstName: 'X' });
  await assert.rejects(call('get', {}, 'stranger'), (e: any) => e.name === 'NOT_FOUND' && !/team/.test(e.message));
});

test('a restricted staff account cannot ship for the shop', async () => {
  db.seed('User', { ...db.table('User').get('kemi')!, accountStatus: 'FROZEN' });
  await assert.rejects(call('get'), /account is restricted/);
});
