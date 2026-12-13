// Run: npx tsx --test amplify/tests/returns.test.ts
// Edge-Del-Return, with the money rule decided for Nigeria: the seller pays the return courier for a wrong or faulty
// item (before it is booked, or the buyer keeps it); the buyer pays when they asked to cancel; Cleer never pays.
import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { returnCaseAction, returnPayer } from '../functions/shared/returns';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/dispute-action/handler');
const act = (sub: string, action: string, payload: any = {}) =>
  Promise.resolve(handler({ identity: { sub }, arguments: { disputeId: 'd', action, payload: JSON.stringify(payload) } } as any, {} as any, () => {}))
    .then(r => JSON.parse(r as string));

// Tunde bought Adaeze's iPhone 13. It came with a cracked screen; Adaeze agreed to refund, so it has to come back.
beforeEach(() => {
  db.tables.clear();
  db.seed('Agreement', { id: 'a', senderId: 'tunde', recipientId: 'adaeze', participants: ['tunde', 'adaeze'], amount: 450000, category: 'physical_goods', status: 'DISPUTED', activeDisputeId: 'd' });
  db.seed('Dispute', { id: 'd', agreementId: 'a', raisedById: 'tunde', respondentId: 'adaeze', participants: ['tunde', 'adaeze'], reason: 'not_as_described', status: 'UNDER_REVIEW', stage: 'IN_REVIEW', awaitingReturn: true, returnPayer: 'SELLER' });
});

test('who pays the return courier', () => {
  assert.equal(returnPayer({ senderId: 'tunde' }, false), 'SELLER', 'the seller agreed to a problem the buyer reported');
  assert.equal(returnPayer({ senderId: 'tunde', cancelRequestedById: 'tunde' }, true), 'BUYER', 'the buyer asked to cancel');
  assert.equal(returnPayer({ senderId: 'tunde', cancelRequestedById: 'adaeze' }, true), 'SELLER');
  assert.match(returnCaseAction('SELLER', 48), /within 48 hours the buyer keeps the item/);
  assert.match(returnCaseAction('BUYER', 48), /Return to sender/);
});

test('"Adaeze said I can keep it": nothing moves on the buyer’s word; the seller confirms and the refund goes out', async () => {
  await act('tunde', 'askKeep');
  assert.equal(db.table('Agreement').get('a')!.status, 'DISPUTED');
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'adaeze' && x.heading === 'Can the buyer keep the item?'));
  await assert.rejects(act('tunde', 'letKeep'), /NOT_AVAILABLE/);
  assert.deepEqual(await act('adaeze', 'letKeep'), { ok: true, outcome: 'REFUND_BUYER' });
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.status, 'CANCELLED');
  assert.equal(a.cancelReason, 'DISPUTE_BUYER');
  assert.equal(db.table('Dispute').get('d')!.decision, 'REFUND_BUYER');
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'tunde' && x.heading === 'You can keep the item'));
});

test('the seller confirms the item is back: the refund goes out', async () => {
  assert.deepEqual(await act('adaeze', 'itemBack'), { ok: true, outcome: 'REFUND_BUYER' });
  assert.equal(db.table('Agreement').get('a')!.status, 'CANCELLED');
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'tunde' && x.heading === 'The seller has the item back'));
});

// ---- Cleer books the return itself (no staff step) ----
import { sealAddress } from '../functions/shared/courier-quote';
import { bookReturn, bookPaidReturns, expireUnpaidReturns, sellerReturnCharge } from '../functions/shared/return-shipping';
import { applyCourierStatus } from '../functions/shared/courier-status';

const KEY = 'test-handover-key';
const client = db.client();
function routeFixture(payer: 'SELLER' | 'BUYER') {
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, activeShipmentId: 's1', deliveryFee: 2500, deliveryFeeState: 'BOOKED', shortCode: 'CLR-7KQ2', description: 'iPhone 13',
    deliveryDropoff: sealAddress(KEY, { name: 'Home', address: '12 Admiralty Way, Lekki', state: 'Lagos' }), deliveryQuote: JSON.stringify({ weightKg: 1 }) });
  db.seed('Shipment', { id: 's1', agreementId: 'a', method: 'COURIER', kind: 'COURIER_BOOKED', provider: 'mock', providerRef: 'MOCK1', status: 'DELIVERED',
    pickup: { name: 'Adaeze Gadgets', address: '5 Allen Avenue, Ikeja', state: 'Lagos' }, participants: ['tunde', 'adaeze'] });
  db.seed('User', { id: 'tunde', firstName: 'Tunde', phoneNumber: '+2348031234567' });
  db.seed('User', { id: 'adaeze', firstName: 'Adaeze', phoneNumber: '+2348039876543' });
  db.seed('Dispute', { ...db.table('Dispute').get('d')!, returnPayer: payer });
}

test('the buyer pays (they asked to cancel): booked at once, the price comes out of their refund', async () => {
  routeFixture('BUYER');
  const r: any = await bookReturn(client, KEY, db.table('Agreement').get('a'), db.table('Dispute').get('d'), 'tunde');
  assert.equal(r.state, 'BOOKED');
  const ret = db.table('Shipment').get('ret-d')!;
  assert.equal(ret.status, 'BOOKED');
  assert.equal(ret.returnForDisputeId, 'd');
  assert.match(ret.providerRef, /^MOCK/);
  assert.equal(ret.dropoff.address, '5 Allen Avenue, Ikeja', 'back to the seller’s pickup address');
  assert.equal(db.table('Agreement').get('a')!.deliveryChargesBuyer, r.price, 'a Return to sender charge on the buyer');
  assert.equal(db.table('Agreement').get('a')!.activeShipmentId, 's1', 'the deal’s own delivery is untouched');
  // Asking again books nothing more.
  await bookReturn(client, KEY, db.table('Agreement').get('a'), db.table('Dispute').get('d'), 'tunde');
  assert.equal(db.rows('Shipment').filter((x: any) => x.returnForDisputeId).length, 1);
});

test('the seller pays (a wrong or faulty item): asked first, booked by the sweep once paid, and the scan refunds the buyer', async () => {
  routeFixture('SELLER');
  const r: any = await bookReturn(client, KEY, db.table('Agreement').get('a'), db.table('Dispute').get('d'), 'tunde');
  assert.equal(r.state, 'WAITING_FOR_SELLER');
  const pay = db.table('Agreement').get(r.paymentId)!;
  assert.equal(pay.amount, sellerReturnCharge(r.price));
  assert.equal(pay.senderId, 'adaeze');
  assert.equal(pay.deliveryParentAgreementId, 'a');
  assert.ok(pay.shortCode.startsWith('RETPAY-'));
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'adaeze' && x.heading === 'Pay for the return courier'));
  assert.equal(db.rows('Shipment').filter((x: any) => x.returnForDisputeId).length, 0, 'nothing booked before the seller pays');

  db.seed('Agreement', { ...pay, status: 'FUNDED' });
  await bookPaidReturns(client, KEY);
  const ret = db.table('Shipment').get('ret-d')!;
  assert.equal(ret.status, 'BOOKED');
  assert.equal(db.table('Agreement').get(r.paymentId)!.deliveryFeeState, 'BOOKED', 'the seller’s payment is spent on the courier');
  assert.equal(db.table('Dispute').get('d')!.returnState, 'BOOKED');

  // The courier delivers it back to the seller: the buyer is refunded, no one taps anything.
  await applyCourierStatus(client, ret, 'mock', { providerRef: ret.providerRef, status: 'DELIVERED', occurredAt: new Date().toISOString() });
  assert.equal(db.table('Agreement').get('a')!.status, 'CANCELLED');
  assert.equal(db.table('Dispute').get('d')!.returnState, 'BACK');
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'tunde' && x.heading === 'The item is back with the seller'));
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'adaeze' && x.heading === 'The returned item reached you'));
});

test('the seller doesn’t pay within 48 hours: the buyer keeps the item and is refunded', async () => {
  routeFixture('SELLER');
  const r: any = await bookReturn(client, KEY, db.table('Agreement').get('a'), db.table('Dispute').get('d'), 'tunde');
  await expireUnpaidReturns(client, Date.now() + 47 * 3_600_000);
  assert.equal(db.table('Agreement').get('a')!.status, 'DISPUTED', 'not yet');
  await expireUnpaidReturns(client, Date.now() + 49 * 3_600_000);
  assert.equal(db.table('Agreement').get('a')!.status, 'CANCELLED');
  assert.equal(db.table('Dispute').get('d')!.decision, 'REFUND_BUYER');
  assert.equal(db.table('Agreement').get(r.paymentId)!.status, 'CANCELLED');
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'adaeze' && x.heading === 'The buyer keeps the item'));
});

test('a funded return that costs more requests the difference and uses both payments once', async () => {
  routeFixture('SELLER');
  const deal = () => db.table('Agreement').get('a')!;
  const dispute = () => db.table('Dispute').get('d')!;
  const first: any = await bookReturn(client, KEY, deal(), dispute(), 'tunde');
  const original = db.table('Agreement').get(first.paymentId)!;
  db.seed('Agreement', { ...original, status: 'FUNDED', amount: 100, deliveryFee: 100 });
  const more: any = await bookReturn(client, KEY, deal(), dispute(), 'adaeze');
  assert.equal(more.state, 'WAITING_FOR_SELLER');
  assert.notEqual(more.paymentId, first.paymentId);
  const next = db.table('Agreement').get(more.paymentId)!;
  assert.equal(next.amount, sellerReturnCharge(more.price) - 100);
  db.seed('Agreement', { ...next, status: 'FUNDED' });
  await bookPaidReturns(client, KEY);
  await bookPaidReturns(client, KEY);
  assert.equal(dispute().returnState, 'BOOKED');
  assert.equal(db.rows('Shipment').filter(row => row.returnForDisputeId === 'd').length, 1);
  assert.equal(db.table('Agreement').get(first.paymentId)?.deliveryBookedPrice, 100);
  assert.equal(db.table('Agreement').get(more.paymentId)?.deliveryBookedPrice, more.price - 100);
});
