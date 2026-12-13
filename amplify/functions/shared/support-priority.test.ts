import test from 'node:test';
import assert from 'node:assert/strict';
import { hasPrioritySupport, supportQueue } from './support-priority';

const gold = { kycTier: 'NIN', completedCount: 60, lostDisputes: 0 };
const platinum = { kycTier: 'BUSINESS', completedCount: 250 };
const silver = { kycTier: 'NIN', completedCount: 30, lostDisputes: 0 };
// Enough deals for Gold, but no verified ID: the level is Silver, so no priority.
const manyDealsNoId = { kycTier: 'PHONE', completedCount: 80, lostDisputes: 0 };

test('only Gold and Platinum have priority support, by their real level', () => {
  assert.equal(hasPrioritySupport(gold), true);
  assert.equal(hasPrioritySupport(platinum), true);
  assert.equal(hasPrioritySupport(silver), false);
  assert.equal(hasPrioritySupport(manyDealsNoId), false);
  assert.equal(hasPrioritySupport(null), false);
});

test('the staff queue puts priority chats first and keeps the usual order within each group', () => {
  const users = new Map<string, any>([['g', gold], ['p', platinum], ['s', silver]]);
  const q = supportQueue([
    { id: 'silver-newest', userId: 's', updatedAt: '2026-12-10T12:00:00Z' },
    { id: 'gold-older', userId: 'g', updatedAt: '2026-12-10T09:00:00Z' },
    { id: 'unknown-person', userId: 'x', createdAt: '2026-12-10T11:00:00Z' },
    { id: 'platinum-newer', userId: 'p', updatedAt: '2026-12-10T10:00:00Z' },
    { id: 'whatsapp-no-account', updatedAt: '2026-12-10T08:00:00Z' },
  ] as any[], users);
  assert.deepEqual(q.map((t: any) => t.id), ['platinum-newer', 'gold-older', 'silver-newest', 'unknown-person', 'whatsapp-no-account']);
  assert.deepEqual(q.map(t => [t.level, t.priority]), [['PLATINUM', true], ['GOLD', true], ['SILVER', false], [null, false], [null, false]]);
});
