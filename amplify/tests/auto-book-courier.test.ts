import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// The buyer paid for the item and a courier: Cleer books that courier, so the seller only packs. Nothing is booked on
// credit, each deal is tried once, and a customer can never start the sweep.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler: delivery } = await import('../functions/delivery-action/handler');

const call = async (action: string, payload: any = {}, sub = 'buyer', agreementId = 'a') =>
  JSON.parse(await Promise.resolve(delivery({ identity: { sub }, arguments: { agreementId, action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})) as string);
const sweep = async () => JSON.parse(await Promise.resolve(delivery({ mode: 'autoBookPaid' } as any, {} as any, () => {})) as string);
const pickup = { name: 'Ada Stores', address: '12 Allen Avenue, Ikeja', state: 'Lagos', phone: '+2348012345678' };
const dropoff = { name: 'Buyer Person', address: '5 Bode Thomas Street, Surulere', state: 'Lagos', phone: '08098765432' };
const agreement = () => db.table('Agreement').get('a')!;
const sellerNotices = () => db.rows('Activity').filter(r => r.userId === 'seller').map(r => r.heading);

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', identityId: 'buyer-storage', firstName: 'Buyer', lastName: 'Person', phoneNumber: '+234' });
  db.seed('User', { id: 'seller', identityId: 'seller-storage', firstName: 'Seller', lastName: 'Person', accountStatus: 'ACTIVE' });
  db.seed('Storefront', { id: 'shop', ownerId: 'seller', status: 'LIVE', pickupPlace: JSON.stringify(pickup), courierReady: true });
  db.seed('Listing', { id: 'l1', storefrontId: 'shop', ownerId: 'seller', title: 'Shoes', price: 10000, category: 'physical_goods', active: true, deliveryMethods: ['COURIER'], weightKg: 1.5 });
  db.seed('Agreement', { id: 'a', shortCode: 'AAAA-BBBB', amount: 10000, currency: 'NGN', category: 'physical_goods', disbursementType: 'ONE_TIME', status: 'AWAITING_FUNDING', senderId: 'buyer', recipientId: 'seller',
    participants: ['buyer', 'seller'], storefrontListingId: 'l1', storefrontQuantity: 1, recipientAccountNumber: '0123456789', recipientBankCode: '058', description: 'Shoes' });
});

/** The buyer picks a courier price and pays: the deal is paid with ₦`short` less delivery money than today's price. */
async function paidWithCourier(short = 0, fundedAt = new Date().toISOString()) {
  const q = (await call('prequote', { listingId: 'l1', quantity: 1, dropoff }, 'buyer', '-')).quotes[0];
  await call('selectQuote', { quoteToken: q.quoteToken });
  db.seed('Agreement', { ...agreement(), status: 'FUNDED', fundedAt, deliveryFee: q.price - short, amount: 10000 + q.price - short });
  return q;
}

test('a paid order with a paid courier is booked for the seller, once, and the seller is told to pack', async () => {
  const q = await paidWithCourier();
  assert.deepEqual(await sweep(), { seen: 1, booked: 1, left: 0 });
  const a = agreement();
  assert.ok(a.activeShipmentId, 'a delivery now exists');
  const shipment = db.table('Shipment').get(a.activeShipmentId)!;
  assert.equal(shipment.method, 'COURIER');
  assert.equal(shipment.provider, q.provider);
  assert.equal(a.deliveryFeeState, 'BOOKED');
  assert.deepEqual(sellerNotices().filter(h => /courier/i.test(h)).sort(), ['Booking the courier for you', 'Courier booked: pack the order']);
  // The next run finds nothing to do, and never books a second courier.
  assert.deepEqual(await sweep(), { seen: 0, booked: 0, left: 0 });
  assert.equal(db.rows('Shipment').length, 1);
});

test('when today’s price is above what the buyer paid, nothing is booked on credit and the seller is asked to arrange it', async () => {
  await paidWithCourier(500);
  assert.deepEqual(await sweep(), { seen: 1, booked: 0, left: 1 });
  assert.equal(agreement().activeShipmentId ?? null, null);
  assert.equal(agreement().deliveryFeeState, 'QUOTED', 'the buyer’s delivery money is untouched');
  assert.ok(sellerNotices().includes('Book the courier for this order'));
  // Tried once: a later run leaves it to the seller.
  assert.deepEqual(await sweep(), { seen: 1, booked: 0, left: 0 });
  assert.equal(sellerNotices().filter(h => h === 'Book the courier for this order').length, 1);
});

test('orders paid long ago, the shop’s own rider, and deals with a delivery under way are left alone', async () => {
  await paidWithCourier(0, new Date(Date.now() - 25 * 3_600_000).toISOString());
  assert.deepEqual(await sweep(), { seen: 0, booked: 0, left: 0 });

  db.seed('Agreement', { ...agreement(), fundedAt: new Date().toISOString(), deliveryQuote: JSON.stringify({ provider: 'own_rider', service: 'Seller’s own rider', price: 2000 }) });
  assert.deepEqual(await sweep(), { seen: 0, booked: 0, left: 0 });

  db.seed('Agreement', { ...agreement(), status: 'AWAITING_FUNDING' });
  assert.deepEqual(await sweep(), { seen: 0, booked: 0, left: 0 });
  assert.equal(db.rows('Shipment').length, 0);
});

test('a customer cannot start the sweep', async () => {
  await paidWithCourier();
  await assert.rejects(Promise.resolve(delivery({ mode: 'autoBookPaid', identity: { sub: 'buyer' }, arguments: { agreementId: 'a', action: 'autoBookPaid', payload: '{}' } } as any, {} as any, () => {})), /UNKNOWN_ACTION|FORBIDDEN|NOT_ALLOWED/);
  assert.equal(db.rows('Shipment').length, 0);
});
