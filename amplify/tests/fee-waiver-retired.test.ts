import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { marshall } from '@aws-sdk/util-dynamodb';
import { FakeDb } from '../test-support/fake-backend';

// Owner decision (Dec 2026): Cleer never absorbs a fee. Fee-free promos are retired; every deal's 2% payment fee is
// paid by the buyer or the seller per its feeBearer. Deals already paid under a waiver keep what was collected.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler: growth } = await import('../functions/growth-action/handler');
const { handler: write } = await import('../functions/client-write/handler');
const { handler: volume } = await import('../functions/track-account-volume/handler');
const { refundBreakdown, gatewayFeeFor } = await import('../functions/shared/rules');

const call = (action: string, payload: any = {}, sub = 'buyer') => Promise.resolve(growth({ identity: { sub }, arguments: { action, payload: JSON.stringify(payload) } } as any, {} as any, () => {}));
const created = (a: any) => ({ Records: [{ eventID: 'e', eventName: 'INSERT', dynamodb: { SequenceNumber: '1', NewImage: marshall(a, { removeUndefinedValues: true }) } }] }) as any;

beforeEach(() => {
  db.tables.clear();
  for (const id of ['buyer', 'seller']) db.seed('User', { id, firstName: id, lastName: 'Person', level: 'BRONZE', accountStatus: 'ACTIVE' });
});

test('no promo is offered or created: onboarding, the home card and a quiet customer coming back', async () => {
  await call('onboard', {});
  assert.equal(db.rows('Promo').length, 0);
  // A quiet customer with a completed deal used to get a win-back fee-free deal.
  db.seed('User', { ...db.table('User').get('buyer'), completedCount: 3, lastDealAt: '2026-01-01T00:00:00.000Z' });
  assert.equal(JSON.parse(await call('activePromo') as string), null);
  // An old promo row with uses left is not offered either.
  db.seed('Promo', { id: 'EXIT_OFFER-buyer', userId: 'buyer', kind: 'EXIT_OFFER', label: 'old', maxAmount: 1_000_000, usesLeft: 1, expiresAt: '2999-01-01T00:00:00.000Z' });
  assert.equal(JSON.parse(await call('activePromo') as string), null);
  assert.equal(db.rows('Promo').length, 1);
});

test('a deal created with an old promo still has its fee: the promo is taken off, not applied', async () => {
  db.seed('Promo', { id: 'FIRST_FREE-buyer', userId: 'buyer', kind: 'FIRST_FREE', label: 'old', maxAmount: 100_000, usesLeft: 1, expiresAt: '2999-01-01T00:00:00.000Z' });
  const a = db.seed('Agreement', { id: 'new', senderId: 'buyer', recipientId: 'seller', amount: 5000, currency: 'NGN', feeBearer: 'SENDER', status: 'AWAITING_RECIPIENT', promoId: 'FIRST_FREE-buyer' });
  await volume(created(a), {} as any, () => {});
  const after = db.table('Agreement').get('new')!;
  assert.ok(!after.feeWaived);
  assert.ok(!after.promoId);
  assert.equal(db.table('Promo').get('FIRST_FREE-buyer')!.usesLeft, 1);
});

test('the app is shown the fee on an unpaid deal still carrying an old waiver, and no fee on one paid under it', async () => {
  db.seed('Agreement', { id: 'unpaid', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], amount: 5000, status: 'AWAITING_FUNDING', initiatorRole: 'SENDER', feeWaived: true });
  db.seed('Agreement', { id: 'paid', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], amount: 5000, status: 'IN_PROGRESS', initiatorRole: 'SENDER', feeWaived: true, fundedAt: '2026-11-01T00:00:00.000Z' });
  const ctx = JSON.parse(await write({ identity: { sub: 'buyer' }, arguments: { action: 'agreementContext', input: JSON.stringify({ ids: ['unpaid', 'paid'] }) } } as any));
  assert.equal(ctx.unpaid.feeWaived, false);
  assert.equal(ctx.paid.feeWaived, true);
});

test('refunds on a deal paid under an old waiver return what was paid, never a fee nobody paid, never twice', () => {
  const fee = gatewayFeeFor(100_000);
  for (const reason of ['MUTUAL', 'SELLER_CANCEL', 'SELLER_NO_DELIVERY', 'BUYER_BEFORE_ACCEPT'] as const) {
    // The buyer paid exactly the deal amount: they get that back, and no fee is kept from them or charged to the seller.
    const b = refundBreakdown({ paid: 100_000, gatewayFee: fee, reason, feeWaived: true });
    assert.equal(b.refund, 100_000, reason);
    assert.equal(b.feeKept, 0, reason);
    assert.equal(b.recoverFromSeller, 0, reason);
    // A bank transfer that carried 1,500 extra already went back to their rewards balance: it is not refunded again.
    assert.equal(refundBreakdown({ paid: 101_500, gatewayFee: fee, reason, feeWaived: true, creditedBack: 1_500 }).refund, 100_000, reason);
  }
  // A normal deal is unchanged: the fee the buyer paid is kept on a mutual cancel.
  assert.equal(refundBreakdown({ paid: 100_000 + fee, gatewayFee: fee, reason: 'MUTUAL' }).refund, 100_000);
});
