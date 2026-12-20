import test from 'node:test';
import assert from 'node:assert/strict';
import { nextActions, ACTION_TITLES } from './deals';

test('"I can’t send this" is offered only to the seller, and only between payment and sending', () => {
  assert.deepEqual(nextActions({ status: 'FUNDED' }, 'seller'), ['track', 'cantsend', 'problem']);
  assert.deepEqual(nextActions({ status: 'FUNDED' }, 'buyer'), ['track', 'problem']);
  assert.deepEqual(nextActions({ status: 'IN_PROGRESS' }, 'seller'), ['track', 'problem']);
  assert.ok(!nextActions({ status: 'READY_FOR_RELEASE' }, 'seller').includes('cantsend'));
  assert.ok(!nextActions({ status: 'AWAITING_FUNDING' }, 'seller').includes('cantsend'));
  assert.ok(ACTION_TITLES.cantsend.length <= 20, 'fits a WhatsApp button');
});
