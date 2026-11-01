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
