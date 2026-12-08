import test from 'node:test';
import assert from 'node:assert/strict';
import { linkChannel, linkSales } from './link-sales';

test('counts paid orders for this link only, split into received and held, by channel', () => {
  const s = linkSales('l1', [
    { paymentLinkId: 'l1', status: 'RELEASED', amount: 45_000, paymentLinkChannel: 'VIDEO' },
    { paymentLinkId: 'l1', status: 'RELEASED', amount: 45_000, paymentLinkChannel: 'video' },
    { paymentLinkId: 'l1', status: 'IN_PROGRESS', amount: 45_000, paymentLinkChannel: 'QR' },
    { paymentLinkId: 'l1', status: 'AWAITING_FUNDING', amount: 45_000 },
    { paymentLinkId: 'l1', status: 'CANCELLED', amount: 45_000 },
    { paymentLinkId: 'l2', status: 'RELEASED', amount: 99_000 },
  ]);
  assert.equal(s.orders, 3);
  assert.equal(s.received, 90_000);
  assert.equal(s.held, 45_000);
  assert.deepEqual(s.byChannel, [{ channel: 'VIDEO', orders: 2, amount: 90_000 }, { channel: 'QR', orders: 1, amount: 45_000 }]);
});

test('an unknown channel counts as a plain link', () => {
  assert.equal(linkChannel('tiktok'), 'LINK');
  assert.equal(linkChannel(undefined), 'LINK');
  assert.equal(linkChannel('status'), 'STATUS');
});
