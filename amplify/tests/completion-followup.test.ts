import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { alreadyRatedDeal, canRateCompletedDeal, completionFollowupId, sendCompletionFollowup } from '../functions/shared/completed-deal-followup';

function setup() {
  const db = new FakeDb();
  db.seed('User', { id: 'buyer', firstName: 'Amaka' });
  db.seed('User', { id: 'seller', firstName: 'Ada', completionFollowups: true });
  const agreement = db.seed('Agreement', { id: 'deal', senderId: 'buyer', recipientId: 'seller',
    participants: ['buyer', 'seller'], status: 'RELEASED' });
  return { db, agreement, client: db.client() };
}

test('receipt follow-up is owner opted in, buyer-only and idempotent when stream records repeat', async () => {
  const { db, agreement, client } = setup();
  await Promise.all([sendCompletionFollowup(client, agreement), sendCompletionFollowup(client, agreement)]);
  const [activity] = db.rows('Activity');
  assert.equal(db.rows('Activity').length, 1);
  assert.equal(activity.id, completionFollowupId('deal', 'buyer'));
  assert.equal(activity.userId, 'buyer');
  assert.equal(activity.entityId, 'deal');
  assert.match(activity.supportingText, /leave a rating/);
  db.seed('User', { id: 'seller', completionFollowups: false });
  assert.equal(await sendCompletionFollowup(client, { ...agreement, id: 'another-deal' }), false);
  assert.equal(db.rows('Activity').length, 1);
});

test('no rating reminder is sent for payouts in flight, cancellations, disputes or rider fees', async () => {
  const { db, agreement, client } = setup();
  for (const excluded of [{ status: 'PROCESSING_RELEASE' }, { cancelledAt: '2026-11-22' },
    { statusReason: 'SPLIT:50' }, { statusReason: 'DISPUTE:RELEASE_TO_SELLER' }, { serviceKind: 'RIDER_DELIVERY' }]) {
    assert.equal(await sendCompletionFollowup(client, { ...agreement, ...excluded }), false);
  }
  assert.equal(db.rows('Activity').length, 0);
  assert.equal(canRateCompletedDeal(agreement, 'other'), false);
});

test('a buyer who has already rated receives the receipt prompt without a reminder to rate again', async () => {
  const { db, agreement, client } = setup();
  db.seed('Rating', { id: 'legacy', raterId: 'buyer', agreementId: 'deal' });
  assert.equal(await alreadyRatedDeal(client, 'deal', 'buyer'), true);
  await sendCompletionFollowup(client, agreement);
  assert.doesNotMatch(db.rows('Activity')[0].supportingText, /leave a rating/);
});
