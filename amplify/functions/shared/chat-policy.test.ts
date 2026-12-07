import test from 'node:test';
import assert from 'node:assert/strict';
import { chatAccepted, canSendChat } from './chat-policy';
const a = { senderId: 'buyer', recipientId: 'seller', initiatorRole: 'SENDER', status: 'AWAITING_FUNDING' };
test('buyer-created chat waits for seller acceptance', () => {
  assert.equal(chatAccepted(a), false);
  assert.equal(canSendChat({ ...a, acceptedAt: new Date().toISOString() }), true);
});
test('seller publication and buyer joining open chat, missing and rejected participants do not', () => {
  assert.equal(chatAccepted({ ...a, initiatorRole: 'RECIPIENT' }), true);
  assert.equal(chatAccepted({ ...a, initiatorRole: 'RECIPIENT', recipientId: null }), false);
  assert.equal(chatAccepted({ ...a, acceptedAt: 'now', status: 'REJECTED' }), false);
  assert.equal(canSendChat({ ...a, acceptedAt: 'now', status: 'RELEASED' }), false);
});

test('funding does not bypass the seller acceptance requirement', () => {
  for (const status of ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'DISPUTED', 'RELEASED']) {
    assert.equal(chatAccepted({ ...a, status }), false);
    assert.equal(chatAccepted({ ...a, status, acceptedAt: '2026-11-04T00:00:00Z' }), true);
    assert.equal(chatAccepted({ ...a, status, initiatorRole: 'RECIPIENT' }), true);
  }
});
