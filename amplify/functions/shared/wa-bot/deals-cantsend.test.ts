import test from 'node:test';
import assert from 'node:assert/strict';
import { nextActions, ACTION_TITLES } from './deals';

test('after payment and before sending, either side can ask to cancel: the seller "I can’t send this", the buyer "Cancel my order"', () => {
  assert.deepEqual(nextActions({ status: 'FUNDED' }, 'seller'), ['track', 'cantsend', 'problem']);
  assert.deepEqual(nextActions({ status: 'FUNDED' }, 'buyer'), ['track', 'askcancel', 'problem']);
  for (const status of ['IN_PROGRESS', 'READY_FOR_RELEASE', 'AWAITING_FUNDING', 'RELEASED']) {
    for (const role of ['seller', 'buyer'] as const) {
      const actions = nextActions({ status }, role);
      assert.ok(!actions.includes('cantsend') && !actions.includes('askcancel') && !actions.includes('agreecancel'), `${status} ${role}`);
    }
  }
});

test('while a request to cancel is waiting, the one who asked waits and the other agrees or keeps the deal', () => {
  const bySeller = { status: 'FUNDED', cancelRequestStatus: 'PENDING', cancelRequestedById: 's1', senderId: 'b1', recipientId: 's1' };
  assert.deepEqual(nextActions(bySeller, 'seller'), ['track', 'problem']);
  assert.deepEqual(nextActions(bySeller, 'buyer'), ['agreecancel', 'refusecancel', 'problem']);
  const byBuyer = { ...bySeller, cancelRequestedById: 'b1' };
  assert.deepEqual(nextActions(byBuyer, 'buyer'), ['track', 'problem']);
  assert.deepEqual(nextActions(byBuyer, 'seller'), ['agreecancel', 'refusecancel', 'problem']);
  // A request that was declined or decided no longer blocks a new one.
  assert.deepEqual(nextActions({ ...bySeller, cancelRequestStatus: 'DECLINED' }, 'buyer'), ['track', 'askcancel', 'problem']);
});

test('every button title fits a WhatsApp button', () => {
  for (const title of Object.values(ACTION_TITLES)) assert.ok(title.length <= 20, title);
});
