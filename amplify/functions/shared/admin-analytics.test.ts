import test from 'node:test';
import assert from 'node:assert/strict';
import { adminAnalytics } from './admin-analytics';
test('analytics separates gateway fees from revenue and uses Lagos day boundaries', () => {
  const now = new Date('2026-11-01T12:00:00Z');
  const rows = [{ id: 'a', amount: 1000, category: 'PHYSICAL_GOODS', status: 'CANCELLED', createdAt: '2026-10-31T23:01:00Z' }];
  const txs = [{ status: 'SUCCESSFUL', amount: 1020, gatewayFee: 20, cleerFee: 0, paymentMethodType: 'BANK_TRANSFER', createdAt: rows[0].createdAt }, { status: 'PENDING', amount: 9999, createdAt: rows[0].createdAt }];
  const analytics = adminAnalytics(rows, txs, [], [{ entityType: 'AGREEMENT', entityId: 'a', oldStatus: 'FUNDED', newStatus: 'CANCELLED' }], 1, now);
  assert.equal(analytics.agreementCount, 1); assert.equal(analytics.paidVolume, 1020);
  assert.equal(analytics.cleerRevenue, 0); assert.equal(analytics.gatewayFees, 20);
  assert.equal(analytics.daily[0].day, '2026-11-01'); assert.equal(analytics.funnel.find(f => f.stage === 'funded')!.count, 1);
  assert.throws(() => adminAnalytics([], [], [], [], 1000, now), /INVALID_PERIOD/);
});

test('all-time totals match stored agreements while the chart stays bounded and explicitly reports its range', () => {
  const now = new Date('2026-11-13T12:00:00Z');
  const agreements = [
    { id: 'old', amount: 100, status: 'CANCELLED', createdAt: '2020-01-01T00:00:00Z' },
    { id: 'new', amount: 200, status: 'DRAFT', createdAt: '2026-11-13T10:00:00Z' },
    { id: 'legacy', amount: 50, status: 'DRAFT' },
  ];
  const all = adminAnalytics(agreements, [], [{ createdAt: '2020-01-01T00:00:00Z' }], [{ entityType: 'AGREEMENT', entityId: 'old', oldStatus: 'FUNDED', newStatus: 'CANCELLED' }], 0, now);
  assert.equal(all.agreementCount, 3); assert.equal(all.agreementValue, 350); assert.equal(all.newUsers, 1);
  assert.equal(all.from, null); assert.equal(all.trendDays, 90); assert.equal(all.daily.length, 90);
  assert.equal(all.daily.reduce((n, d) => n + d.count, 0), 1);
  assert.equal(all.funnel.find(s => s.stage === 'funded')!.count, 1);
  assert.equal(adminAnalytics(agreements, [], [], [], 7, now).agreementCount, 1);
});
