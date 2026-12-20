// CEO, 20 Dec 2026: a seller who has been paid but has not sent anything can cancel alone, and the buyer is refunded.
import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { cancelAction, cancelOptions } from '../functions/shared/cancel';

function setup(overrides = {}) {
  const db = new FakeDb();
  const agreement = db.seed('Agreement', {
    id: 'sale', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'],
    currency: 'NGN', amount: 25000, disbursementType: 'ONE_TIME', category: 'physical_goods', status: 'FUNDED', ...overrides,
  });
  db.seed('Transaction', { id: 'paid', agreementId: 'sale', status: 'SUCCESSFUL', amount: 25775, gatewayFee: 775 });
  return { agreement, db, client: db.client() };
}

test('paid and not sent: the seller cancels alone, once, and the deal ends as the seller’s cancellation', async () => {
  const { db, client, agreement } = setup();
  const options = await cancelOptions(client, agreement, 'seller');
  assert.equal(options.canCancelNow, true);
  assert.equal(options.cancelNowReason, 'SELLER_CANCEL');
  assert.equal(options.canRequest, false, 'no need to ask the buyer');
  const tries = await Promise.allSettled(Array.from({ length: 2 }, () => cancelAction(client, 'seller', 'cancelNow', { agreementId: 'sale' })));
  assert.equal(tries.filter(t => t.status === 'fulfilled').length, 1, 'two taps cancel once');
  assert.equal(db.rows('Agreement')[0].status, 'CANCELLED');
  assert.equal(db.rows('Agreement')[0].cancelReason, 'SELLER_CANCEL');
  assert.equal(db.rows('Agreement')[0].statusReason, 'CANCEL:SELLER_CANCEL');
});

test('the buyer still cannot cancel alone after paying: they ask, and the seller answers', async () => {
  const { client, agreement } = setup();
  const options = await cancelOptions(client, agreement, 'buyer');
  assert.equal(options.canCancelNow, false);
  assert.equal(options.canRequest, true);
  await assert.rejects(cancelAction(client, 'buyer', 'cancelNow', { agreementId: 'sale' }), /NOT_ALLOWED/);
});

test('not once anything is under way: held, disputed, a release started, a milestone deal, or a cancellation with Cleer for review', async () => {
  for (const overrides of [{ autoReleaseBlocked: true }, { payoutHold: true }, { activeDisputeId: 'd1' }, { settlementRevision: 1 },
    { releaseEligibleAt: new Date().toISOString() }, { disbursementType: 'MILESTONES' }, { cancelRequestStatus: 'REVIEW' },
    { status: 'IN_PROGRESS' }, { status: 'READY_FOR_RELEASE' }]) {
    const { client, agreement } = setup(overrides);
    assert.equal((await cancelOptions(client, agreement, 'seller')).canCancelNow, false, JSON.stringify(overrides));
  }
});
