import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { FakeDb } from '../test-support/fake-backend';

// Cleer never books a courier on credit: every courier price is paid into Cleer before the booking, and a booking that
// is closed or never finished leaves no bill for Cleer.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const client = db.client();
(CognitoIdentityProviderClient.prototype as any).send = async (command: any) =>
  command.constructor.name === 'ListUsersCommand' ? { Users: [{ Username: 'login' }] } : command.constructor.name === 'AdminGetUserCommand' ? { UserMFASettingList: ['SOFTWARE_TOKEN_MFA'] } : {};
process.env.USER_POOL_ID = 'pool';
const { handler: delivery } = await import('../functions/delivery-action/handler');
const { handler: admin } = await import('../functions/admin-action/handler');
const { advanceSellerPayments } = await import('../functions/shared/delivery-seller-payment');
const { reviewStuckBookings } = await import('../functions/shared/delivery-booking');
const { cancelAction } = await import('../functions/shared/cancel');
const { shipbubbleErrorKind } = await import('../functions/shared/providers/shipbubble');

const call = async (action: string, payload: any = {}, sub = 'seller') =>
  JSON.parse(await Promise.resolve(delivery({ identity: { sub }, arguments: { agreementId: 'a', action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})) as string);
const act = (action: string, payload: unknown) => (admin as any)({ identity: { sub: 'staff', groups: ['SUPERVISOR'], claims: { jti: 's' } }, arguments: { action, payload: JSON.stringify(payload), reason: 'Settled with the courier by phone' } });
/** Closing a courier booking moves money, so it is four-eyes: the supervisor asks, a super admin approves, the supervisor carries it out. */
async function closeBooking(payload: object) {
  const asked = await act('delivery.close', payload);
  assert.equal(asked.ok, false);
  assert.ok(asked.pendingApprovalId, 'a close without approval must be queued, not carried out');
  db.seed('StaffMember', { id: 'boss', name: 'Boss', status: 'ACTIVE', shift: '00:00–00:00' });
  await (admin as any)({ identity: { sub: 'boss', groups: ['SUPER_ADMIN'], claims: { jti: 'b' } }, arguments: { action: 'approval.decide', payload: JSON.stringify({ id: asked.pendingApprovalId, approve: true }), reason: 'Checked the courier record' } });
  return (admin as any)({ identity: { sub: 'staff', groups: ['SUPERVISOR'], claims: { jti: 's' } }, arguments: { action: 'approval.execute', payload: JSON.stringify({ id: asked.pendingApprovalId }), reason: 'Settled with the courier by phone' } });
}
const pickup = { name: 'Shop', address: '12 Allen Avenue, Ikeja', state: 'Lagos' }, dropoff = { name: 'Buyer', address: '4 Admiralty Way, Lekki', state: 'Lagos', phone: '08000000001' };
const deal = () => db.table('Agreement').get('a')!;

beforeEach(() => {
  db.tables.clear();
  db.seed('StaffMember', { id: 'staff', name: 'Staff', status: 'ACTIVE', shift: '00:00–00:00' });
  db.seed('StaffSecurityPolicy', { id: 'default', requireMoneyReauth: false, blockLinkedAccounts: false, alertOffShift: false });
  db.seed('User', { id: 'buyer', identityId: 'buyer-storage', phoneNumber: '+2348000000001' });
  db.seed('User', { id: 'seller', identityId: 'seller-storage', phoneNumber: '+2348000000002' });
  db.seed('Agreement', { id: 'a', shortCode: 'CLR1', amount: 50000, currency: 'NGN', category: 'physical_goods', disbursementType: 'ONE_TIME', senderId: 'buyer', recipientId: 'seller',
    participants: ['buyer', 'seller'], status: 'FUNDED', description: 'Phone', recipientAccountNumber: '0123456789', recipientBankCode: '058' });
});

/** The seller paid for the courier up front and booked it with the practice courier. */
async function sellerPaidBooking() {
  const q = (await call('quotes', { pickup, dropoff })).quotes[0];
  const { sellerPayment } = await call('requestSellerPayment', { quoteToken: q.quoteToken });
  db.seed('Agreement', { ...db.table('Agreement').get(sellerPayment.id)!, status: 'FUNDED' });
  await call('bookCourier', { quoteToken: q.quoteToken });
  return { payId: sellerPayment.id as string, q };
}

test('the seller sees their own courier payment; the buyer never does', async () => {
  const { payId } = await sellerPaidBooking();
  assert.equal((await call('get')).sellerPayment.id, payId);
  assert.equal((await call('get', {}, 'buyer')).sellerPayment, null);
});

test('a seller payment the courier used stays spent when the deal ends; an unused one goes back to the seller', async () => {
  const { payId } = await sellerPaidBooking();
  await advanceSellerPayments(client);
  assert.equal(db.table('Agreement').get(payId)!.status, 'FUNDED', 'kept while the delivery it paid for is open');
  db.seed('Agreement', { ...deal(), status: 'RELEASED' });
  await advanceSellerPayments(client);
  const used = db.table('Agreement').get(payId)!;
  assert.deepEqual([used.status, used.cancelReason, used.deliveryFeeState], ['CANCELLED', 'MUTUAL', 'BOOKED'], 'closed with the courier part kept');

  // Paid but never used (the seller sent it another way): it goes back to the seller.
  db.seed('Agreement', { ...deal(), status: 'FUNDED', activeShipmentId: null, deliverySellerPaymentId: null, deliverySellerPaymentUsed: false });
  const q = (await call('quotes', { pickup, dropoff })).quotes[0];
  const { sellerPayment } = await call('requestSellerPayment', { quoteToken: q.quoteToken });
  db.seed('Agreement', { ...db.table('Agreement').get(sellerPayment.id)!, status: 'FUNDED' });
  db.seed('Agreement', { ...deal(), status: 'RELEASED' });
  await advanceSellerPayments(client);
  const unused = db.table('Agreement').get(sellerPayment.id)!;
  assert.deepEqual([unused.status, unused.deliveryFeeState], ['CANCELLED', 'QUOTED'], 'nothing spent, so all of it is refunded');
});

test('an unpaid courier payment is cancelled once it is no longer needed', async () => {
  const q = (await call('quotes', { pickup, dropoff })).quotes[0];
  const { sellerPayment } = await call('requestSellerPayment', { quoteToken: q.quoteToken });
  db.seed('Agreement', { ...deal(), status: 'CANCELLED' });
  await advanceSellerPayments(client);
  assert.deepEqual([db.table('Agreement').get(sellerPayment.id)!.status, db.table('Agreement').get(sellerPayment.id)!.cancelReason], ['CANCELLED', 'UNPAID']);
});

test('the deal cannot be cancelled while a courier booking is open; the seller is told to report a problem first', async () => {
  await sellerPaidBooking();
  const o: any = await cancelAction(client, 'seller', 'cancelOptions', { agreementId: 'a' });
  assert.equal(o.courierLive, true);
  assert.equal(o.canRequest, false);
  await assert.rejects(cancelAction(client, 'seller', 'cancelRequest', { agreementId: 'a', reason: 'Buyer changed their mind' }), /COURIER_BOOKED/);
});

test('a courier booked through Cleer cannot be cancelled in the app until its refunds are confirmed', async () => {
  db.seed('Shipment', { id: 's', agreementId: 'a', method: 'COURIER', kind: 'COURIER_BOOKED', provider: 'fez', providerRef: 'FZ1', quotedPrice: 2000, status: 'BOOKED', participants: ['buyer', 'seller'] });
  db.seed('Agreement', { ...deal(), activeShipmentId: 's' });
  await assert.rejects(call('cancel'), /COURIER_CANCEL_UNAVAILABLE/);
  assert.ok(!(await call('get')).actions.includes('cancel'));
});

test('staff close a courier booking: the cost stays paid unless they confirm the courier refunded it', async () => {
  const { payId } = await sellerPaidBooking();
  const shipmentId = deal().activeShipmentId;
  const kept = await closeBooking({ agreementId: 'a' });
  assert.equal(kept.ok, true, JSON.stringify(kept));
  assert.equal(db.table('Shipment').get(shipmentId)!.status, 'CANCELLED');
  assert.deepEqual([deal().activeShipmentId, deal().deliverySellerPaymentUsed], [null, true], 'still spent');
  assert.equal(db.table('Agreement').get(payId)!.deliveryFeeState, 'BOOKED');

  // A second booking, closed with the courier's confirmed refund: the seller's payment is unused again.
  db.seed('Agreement', { ...db.table('Agreement').get(payId)!, deliveryFeeState: 'QUOTED', deliveryBookedPrice: null });
  db.seed('Agreement', { ...deal(), deliverySellerPaymentUsed: false });
  const q = (await call('quotes', { pickup, dropoff })).quotes[0];
  await call('bookCourier', { quoteToken: q.quoteToken });
  const refunded = await closeBooking({ agreementId: 'a', courierRefunded: true });
  assert.equal(refunded.ok, true, JSON.stringify(refunded));
  assert.equal(deal().deliverySellerPaymentUsed, false);
  assert.equal(db.table('Agreement').get(payId)!.deliveryFeeState, 'QUOTED');
});

test('a booking left unfinished goes to staff instead of blocking the deal silently', async () => {
  db.seed('Agreement', { ...deal(), activeShipmentId: 'reserved', deliveryBookingState: 'PENDING', deliveryBookingStartedAt: new Date(Date.now() - 3_600_000).toISOString() });
  await reviewStuckBookings(client, [deal()]);
  assert.equal(deal().deliveryBookingState, 'REVIEW');
  assert.equal(db.rows('ExceptionCase')[0].kind, 'DELIVERY_BOOKING');
});

test('only Shipbubble answers that mean no label exists free the booking slot', () => {
  assert.equal(shipbubbleErrorKind(400, 'Insufficient wallet balance'), 'COURIER_WALLET_LOW');
  assert.equal(shipbubbleErrorKind(422, 'request_token is invalid or expired'), 'COURIER_REJECTED');
  assert.equal(shipbubbleErrorKind(401, 'Unauthenticated'), 'COURIER_REJECTED');
  assert.equal(shipbubbleErrorKind(500, 'Insufficient wallet balance'), 'COURIER_ERROR', 'a server error may still have booked');
  assert.equal(shipbubbleErrorKind(400, 'Something went wrong'), 'COURIER_ERROR');
});

test('a courier the buyer paid for can only go to the address the buyer paid for', async () => {
  const paidTo = { name: 'Buyer', address: '4 Admiralty Way, Lekki', state: 'Lagos', phone: '+2348000000001' };
  db.seed('Agreement', { ...deal(), amount: 52000, deliveryFee: 2000, deliveryFeeState: 'QUOTED', deliveryMethod: 'COURIER',
    deliveryQuote: JSON.stringify({ provider: 'mock', service: 'Standard', price: 2000, cover: 0, markup: 0, weightKg: 1, dropoff: paidTo }) });
  const elsewhere = { name: 'Friend', address: '99 Somewhere Street, Ikeja', state: 'Lagos', phone: '08099999999' };
  const q = (await call('quotes', { pickup, dropoff: elsewhere })).quotes[0];
  // The seller's price token names the buyer's address only by area: no street, no phone, and not the address they typed.
  const body = Buffer.from(String(q.quoteToken).split('.')[0], 'base64url').toString();
  assert.ok(!body.includes('Admiralty') && !body.includes('8000000001') && !body.includes('Somewhere'));
  await call('bookCourier', { quoteToken: q.quoteToken });
  const s = db.rows('Shipment').find((r: any) => r.agreementId === 'a')!;
  // The delivery record (which the seller can read) keeps the area; the courier was booked to the paid address.
  assert.equal(s.dropoff.state, 'Lagos');
  assert.equal(s.dropoff.address, undefined);
});

test('a recorded courier booking with an unfinished agreement goes to review without booking again', async () => {
  db.seed('Agreement', { ...deal(), activeShipmentId: 'reserved', deliveryBookingState: 'PENDING',
    deliveryBookingStartedAt: new Date(Date.now() - 3_600_000).toISOString() });
  db.seed('Shipment', { id: 'reserved', agreementId: 'a', provider: 'mock', providerRef: 'MOCK1234567890', status: 'BOOKED' });
  await reviewStuckBookings(client, [deal()]);
  assert.equal(deal().deliveryBookingState, 'REVIEW');
  assert.match(db.rows('ExceptionCase')[0].suggestedAction, /MOCK1234567890/);
  assert.equal(db.rows('Shipment').length, 1);
});

test('a courier accepting a booking without returning a response does not receive a second request', async () => {
  const { courierByName } = await import('../functions/shared/providers/courier-provider');
  const prototype = Object.getPrototypeOf(courierByName('mock'));
  const book = prototype.book;
  const q = (await call('quotes', { pickup, dropoff })).quotes[0];
  const { sellerPayment } = await call('requestSellerPayment', { quoteToken: q.quoteToken });
  db.seed('Agreement', { ...db.table('Agreement').get(sellerPayment.id)!, status: 'FUNDED' });
  let bookings = 0;
  prototype.book = async function (...args: unknown[]) {
    await book.apply(this, args);
    bookings++;
    throw new Error('The courier accepted the booking, but the response was lost');
  };
  try {
    await assert.rejects(call('bookCourier', { quoteToken: q.quoteToken }), /BOOKING_PENDING/);
    const reserved = deal().activeShipmentId;
    assert.equal(deal().deliveryBookingState, 'REVIEW');
    await assert.rejects(call('bookCourier', { quoteToken: q.quoteToken }), /BOOKING_PENDING|SHIPMENT_EXISTS|SELLER_PAYMENT_REQUIRED/);
    assert.equal(bookings, 1);
    assert.equal(deal().activeShipmentId, reserved);
    assert.equal(db.rows('ExceptionCase').length, 1);
  } finally {
    prototype.book = book;
  }
});
