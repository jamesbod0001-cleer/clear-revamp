import test from 'node:test';
import assert from 'node:assert/strict';
import { repliesOverdue } from './overview-rollup';

test('a reply is overdue only on an open dispute still waiting for it, after its reply time', () => {
  const now = new Date('2026-12-10T12:00:00Z');
  assert.equal(repliesOverdue([
    { status: 'OPEN', stage: 'AWAITING_RESPONSE', respondBy: '2026-12-10T11:00:00Z' },
    { status: 'UNDER_REVIEW', stage: 'AWAITING_RESPONSE', respondBy: '2026-12-09T11:00:00Z' },
    { status: 'OPEN', stage: 'AWAITING_RESPONSE', respondBy: '2026-12-10T13:00:00Z' },
    { status: 'OPEN', stage: 'AWAITING_RESPONSE', respondBy: null },
    { status: 'OPEN', stage: 'IN_REVIEW', respondBy: '2026-12-10T11:00:00Z' },
    { status: 'RESOLVED', stage: 'AWAITING_RESPONSE', respondBy: '2026-12-10T11:00:00Z' },
  ], now), 2);
});
