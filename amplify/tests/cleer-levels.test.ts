import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// Cleer Levels follow the prototype's table: Bronze needs 1+ completed transaction, so a new account has no level.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { computeLevel, refreshTrust } = await import('../functions/shared/trust');
const { cashbackFor } = await import('../functions/shared/level-perks');
const { inspectionWindowMs, RULES } = await import('../functions/shared/rules');

beforeEach(() => db.tables.clear());

test('no completed deals means no level yet; the first completed deal reaches Bronze', () => {
  assert.equal(computeLevel({}), null);
  assert.equal(computeLevel({ completedCount: 0, kycTier: 'BUSINESS' }), null);
  assert.equal(computeLevel({ completedCount: 1 }), 'BRONZE');
  assert.equal(computeLevel({ completedCount: 24 }), 'BRONZE');
  assert.equal(computeLevel({ completedCount: 25 }), 'SILVER');
  assert.equal(computeLevel({ completedCount: 25, lostDisputes: 1 }), 'BRONZE');
  assert.equal(computeLevel({ completedCount: 50, kycTier: 'NIN' }), 'GOLD');
  assert.equal(computeLevel({ completedCount: 200, kycTier: 'BUSINESS' }), 'PLATINUM');
});

test('a user with no level earns no cashback and gets the standard check window, the same as Bronze', () => {
  assert.equal(cashbackFor(null, 20), 0);
  assert.equal(cashbackFor(null, 20), cashbackFor('BRONZE', 20));
  assert.equal(inspectionWindowMs({ deliveryMethod: 'COURIER', sellerLevel: null }), inspectionWindowMs({ deliveryMethod: 'COURIER', sellerLevel: 'BRONZE' }));
  assert.equal(inspectionWindowMs({ deliveryMethod: 'COURIER', sellerLevel: null }), RULES.inspection.standardMs);
});

test('refreshing trust stores no level for a new account and Bronze after one completed deal', async () => {
  db.seed('User', { id: 'u', completedCount: 0, kycTier: 'PHONE', level: 'BRONZE' });
  await refreshTrust(db.client(), 'u');
  assert.equal(db.table('User').get('u')!.level ?? null, null);
  await refreshTrust(db.client(), 'u', { completedCount: 1 });
  assert.equal(db.table('User').get('u')!.level, 'BRONZE');
});
