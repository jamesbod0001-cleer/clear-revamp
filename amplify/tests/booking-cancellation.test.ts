import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { cancelAction, cancelOptions } from '../functions/shared/cancel';

function setup(overrides = {}) {
  const db = new FakeDb();
  const agreement = db.seed('Agreement', {
    id: 'booking', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'],
    currency: 'NGN', amount: 1000, disbursementType: 'ONE_TIME', status: 'FUNDED',
    bookingStartsAt: new Date(Date.now() + 24 * 3_600_000).toISOString(),
    bookingNoShowPercent: 30, bookingLateCancelAccepted: true, ...overrides,
  });
  db.seed('Transaction', { id: 'paid', agreementId: 'booking', status: 'SUCCESSFUL', amount: 1020, gatewayFee: 20 });
  return { agreement, db, client: db.client() };
}

test('a seller can cancel an unfulfilled paid booking: the buyer gets back everything they paid, fee included, and the seller owes nothing', async () => {
  const { db, client, agreement } = setup();
  const options = await cancelOptions(client, agreement, 'seller');
  assert.equal(options.refundPreview.SELLER_CANCEL?.refund, 1020, 'everything paid: the seller cancelled, so the 20 payment fee goes back too (Cleer absorbs it)');
  assert.equal(options.refundPreview.SELLER_CANCEL?.feeKept, 0);
  assert.equal(options.refundPreview.SELLER_CANCEL?.feeToBuyer, true);
  assert.equal(options.refundPreview.SELLER_CANCEL?.recoverFromSeller, 0);
  await cancelAction(client, 'seller', 'cancelNow', { agreementId: 'booking' });
  assert.equal(db.rows('Agreement')[0].status, 'CANCELLED');
  assert.equal(db.rows('Agreement')[0].cancelReason, 'SELLER_CANCEL');
  assert.equal(db.rows('FeeRecovery').length, 0);
});

test('a buyer within 48 hours starts the agreed 30/70 booking cancellation once', async () => {
  const { db, client } = setup();
  const actions = await Promise.allSettled(Array.from({ length: 2 }, () =>
    cancelAction(client, 'buyer', 'cancelNow', { agreementId: 'booking' })));
  assert.equal(actions.filter(a => a.status === 'fulfilled').length, 1);
  assert.equal(db.rows('Agreement')[0].status, 'PROCESSING_RELEASE');
  assert.equal(db.rows('Agreement')[0].statusReason, 'SPLIT:30');
});

test('late cancellation excludes legacy, early, completed and held bookings', async () => {
  for (const overrides of [{ bookingLateCancelAccepted: false },
    { bookingStartsAt: new Date(Date.now() + 72 * 3_600_000).toISOString() },
    { status: 'READY_FOR_RELEASE' }, { autoReleaseBlocked: true }, { payoutHold: true }]) {
    const { client, agreement } = setup(overrides);
    assert.equal((await cancelOptions(client, agreement, 'buyer')).canCancelNow, false);
  }
});
