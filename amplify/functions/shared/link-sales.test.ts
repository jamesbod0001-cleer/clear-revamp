import test from 'node:test';
import assert from 'node:assert/strict';
import { lagosMonth, linkChannel, linkSales, waitingOrders } from './link-sales';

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

test('PayBtn-8: where sales came from counts this month only, in Lagos time; totals stay all-time', () => {
  const deals = [
    { paymentLinkId: 'l1', status: 'RELEASED', amount: 45_000, paymentLinkChannel: 'VIDEO', createdAt: '2026-12-02T10:00:00Z' },
    { paymentLinkId: 'l1', status: 'FUNDED', amount: 45_000, paymentLinkChannel: 'WEBSITE', createdAt: '2026-11-30T23:30:00Z' }, // 00:30 on 1 Dec in Lagos
    { paymentLinkId: 'l1', status: 'RELEASED', amount: 45_000, paymentLinkChannel: 'QR', createdAt: '2026-11-20T10:00:00Z' },
  ];
  const s = linkSales('l1', deals, '2026-12-10T12:00:00Z');
  assert.equal(s.orders, 3);
  assert.equal(s.received, 90_000);
  assert.deepEqual(s.byChannel.map(c => c.channel).sort(), ['VIDEO', 'WEBSITE']);
  assert.equal(lagosMonth('2026-11-30T23:30:00Z'), '2026-12');
});

test('PayBtn-8: orders paid and held but not sent, newest first, area only', () => {
  const w = waitingOrders('l1', [
    { id: 'a', paymentLinkId: 'l1', status: 'FUNDED', amount: 47_000, deliveryFee: 2_000, deliveryDropoffArea: 'Ikeja', deliveryMethod: 'RIDER', paymentLinkChannel: 'VIDEO', createdAt: '2026-12-10T09:00:00Z', senderId: 'b1' },
    { id: 'b', paymentLinkId: 'l1', status: 'FUNDED', amount: 45_000, createdAt: '2026-12-09T09:00:00Z' },
    { id: 'c', paymentLinkId: 'l1', status: 'FUNDED', amount: 45_000, activeShipmentId: 's1', createdAt: '2026-12-10T10:00:00Z' },
    { id: 'd', paymentLinkId: 'l1', status: 'IN_PROGRESS', amount: 45_000, createdAt: '2026-12-10T11:00:00Z' },
    { id: 'e', paymentLinkId: 'l2', status: 'FUNDED', amount: 45_000, createdAt: '2026-12-10T12:00:00Z' },
  ]);
  assert.deepEqual(w.map(o => o.id), ['a', 'b']);
  assert.equal(w[0].area, 'Ikeja');
  assert.equal(w[0].channel, 'VIDEO');
  assert.equal(w[0].buyerId, 'b1');
  assert.equal(w[1].channel, 'LINK');
  assert.ok(!('deliveryDropoff' in w[0]), 'the sealed address never leaves the server');
});

test('a deal made last month and paid this month counts by when it was paid', () => {
  const made = '2026-11-29T10:00:00.000Z', paid = '2026-12-02T09:00:00.000Z';
  const s = linkSales('l1', [{ paymentLinkId: 'l1', status: 'FUNDED', amount: 5_000, createdAt: made, fundedAt: paid }], '2026-12-10T12:00:00.000Z');
  assert.deepEqual(s.byChannel, [{ channel: 'LINK', orders: 1, amount: 5_000 }]);
  const w = waitingOrders('l1', [
    { id: 'old-deal-paid-last', paymentLinkId: 'l1', status: 'FUNDED', amount: 5_000, createdAt: made, fundedAt: paid },
    { id: 'new-deal-paid-first', paymentLinkId: 'l1', status: 'FUNDED', amount: 5_000, createdAt: '2026-12-01T08:00:00.000Z', fundedAt: '2026-12-01T08:05:00.000Z' },
  ]);
  assert.deepEqual(w.map(o => [o.id, o.paidAt]), [['old-deal-paid-last', paid], ['new-deal-paid-first', '2026-12-01T08:05:00.000Z']]);
});
