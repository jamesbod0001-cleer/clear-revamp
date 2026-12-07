import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// Once the item is sent, delivered or the buyer has confirmed receipt, nobody can cancel the deal. A problem goes
// through a dispute, where staff decide and arrange a return. (Deal ZF9L-EL65-7FTV: the seller asked to cancel 37s
// after the buyer confirmed receipt, the buyer agreed, and the buyer got a full refund while keeping the item.)

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const client = db.client();
const { cancelAction, deliverByFor } = await import('../functions/shared/cancel');

const options = (sub: string) => cancelAction(client, sub, 'cancelOptions', { agreementId: 'a' }) as Promise<any>;

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', phoneNumber: '+2348000000001' });
  db.seed('User', { id: 'seller', phoneNumber: '+2348000000002' });
  db.seed('Agreement', { id: 'a', shortCode: 'CLR1', amount: 3762.5, currency: 'NGN', category: 'physical_goods', disbursementType: 'ONE_TIME', senderId: 'buyer', recipientId: 'seller',
    participants: ['buyer', 'seller'], status: 'IN_PROGRESS', description: 'Phone', recipientAccountNumber: '0123456789', recipientBankCode: '058', fundedAt: '2026-12-03T00:14:14.349Z' });
  db.seed('Transaction', { id: 'COL-1', agreementId: 'a', amount: 3762.5, status: 'SUCCESSFUL', type: 'CHARGE', gatewayFee: 0 });
});

test('before anything is sent, either side may ask to cancel', async () => {
  assert.equal((await options('seller')).canRequest, true);
  assert.equal((await options('buyer')).canRequest, true);
});

test('after the buyer confirmed receipt, neither side can ask to cancel and both are pointed to a dispute', async () => {
  db.seed('Shipment', { id: 's', agreementId: 'a', method: 'COURIER', kind: 'COURIER_PRACTICE', provider: 'mock', status: 'CONFIRMED', participants: ['buyer', 'seller'],
    deliveredAt: '2026-12-03T00:42:25.561Z', confirmedAt: '2026-12-03T00:43:08.642Z' });
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'READY_FOR_RELEASE', activeShipmentId: 's', releaseEligibleAt: '2026-12-03T00:43:08.642Z' });
  for (const who of ['seller', 'buyer']) {
    const o = await options(who);
    assert.equal(o.canRequest, false, who);
    assert.equal(o.mustDispute, true, who);
  }
  await assert.rejects(cancelAction(client, 'seller', 'cancelRequest', { agreementId: 'a', reason: 'Can’t deliver to that area' }), /NOT_ALLOWED/);
});

test('a request made before shipping cannot be accepted after the item was sent', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'READY_FOR_RELEASE', releaseEligibleAt: '2026-12-03T00:43:08.642Z',
    cancelRequestStatus: 'PENDING', cancelRequestedById: 'seller', cancelRequestReason: 'Out of stock', cancelRespondBy: '2099-01-01T00:00:00.000Z' });
  await assert.rejects(cancelAction(client, 'buyer', 'cancelRespond', { agreementId: 'a', accept: true }), /ALREADY_SENT/);
  assert.equal(db.table('Agreement').get('a')!.status, 'READY_FOR_RELEASE', 'nothing was cancelled');
  // Saying no still works, so the deal carries on.
  await cancelAction(client, 'buyer', 'cancelRespond', { agreementId: 'a', accept: false });
  assert.equal(db.table('Agreement').get('a')!.cancelRequestStatus, 'DECLINED');
});

test('a delivery day that ended before payment gives the normal delivery time from payment, not an overdue deadline', () => {
  const paid = Date.parse('2026-12-03T00:14:14.349Z');
  const due = Date.parse(deliverByFor({ expectedReleaseDate: '2026-12-02' }, paid));
  assert.ok(due > paid, 'deadline is after payment');
  assert.equal(deliverByFor({ expectedReleaseDate: '2026-12-10' }, paid), '2026-12-10T22:59:59.000Z');
});

test('a courier booked but never collected by the delivery date goes to staff once, and the buyer is told', async () => {
  const { sweepCancellations } = await import('../functions/shared/cancel');
  db.seed('Shipment', { id: 's', agreementId: 'a', method: 'COURIER', kind: 'COURIER_BOOKED', provider: 'fez', providerRef: 'FZ1', status: 'BOOKED', participants: ['buyer', 'seller'] });
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, activeShipmentId: 's', deliverBy: '2026-01-01T22:59:59.000Z' });
  await sweepCancellations(client);
  await sweepCancellations(client);
  assert.equal(db.rows('ExceptionCase').filter((e: any) => e.id === 'NOT-COLLECTED-s').length, 1);
  assert.ok(db.table('Agreement').get('a')!.noDeliveryNotifiedAt);
  assert.equal(db.rows('Activity').filter((r: any) => r.userId === 'buyer' && r.heading === 'Courier hasn’t collected yet').length, 1);
});
