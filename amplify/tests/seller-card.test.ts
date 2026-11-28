import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { sellerCardFigures } from '../functions/shared/seller-card';

const now = Date.parse('2026-11-26T10:00:00Z');
const at = (daysAgo: number) => new Date(now - daysAgo * 86_400_000).toISOString();

test('a new seller shows no figures rather than a flattering zero', async () => {
  const db = new FakeDb();
  db.seed('Agreement', { id: 'a1', recipientId: 's', fundedAt: at(3), createdAt: at(4), status: 'RELEASED' });
  assert.deepEqual(await sellerCardFigures(db.client(), 's', now), { disputedPercent: null, avgDeliveryDays: null });
});

test('figures come from funded deals in the last year: share disputed and paid-to-delivered time', async () => {
  const db = new FakeDb();
  for (let i = 0; i < 10; i++) {
    db.seed('Agreement', { id: `a${i}`, recipientId: 's', fundedAt: at(20 + i), createdAt: at(21 + i), status: i === 0 ? 'DISPUTED' : 'RELEASED', activeShipmentId: i < 4 ? `sh${i}` : null });
    if (i < 4) db.seed('Shipment', { id: `sh${i}`, deliveredAt: at(20 + i - 2) });
  }
  db.seed('Agreement', { id: 'unpaid', recipientId: 's', createdAt: at(2), status: 'AWAITING_FUNDING' });
  db.seed('Agreement', { id: 'old', recipientId: 's', fundedAt: at(500), createdAt: at(501), status: 'DISPUTED' });
  assert.deepEqual(await sellerCardFigures(db.client(), 's', now), { disputedPercent: 10, avgDeliveryDays: 2 });
});
