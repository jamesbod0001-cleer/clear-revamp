import { test } from 'node:test';
import assert from 'node:assert/strict';
import { previousMonthLagos, monthRange } from './statement';

// Run: npx tsx --test amplify/functions/shared/statement.test.ts
test('previous month uses Lagos time (UTC+1)', () => {
  assert.equal(previousMonthLagos(new Date('2026-11-01T06:00:00Z')), '2026-10');   // job time
  assert.equal(previousMonthLagos(new Date('2026-10-31T23:30:00Z')), '2026-10');   // already 1 Nov in Lagos
  assert.equal(previousMonthLagos(new Date('2026-10-31T22:30:00Z')), '2026-09');   // still 31 Oct in Lagos
  assert.equal(previousMonthLagos(new Date('2027-01-01T06:00:00Z')), '2026-12');   // year rollover
});

test('month range is [1st, next 1st)', () => {
  const r = monthRange('2026-12');
  assert.equal(r.from.toISOString(), '2026-12-01T00:00:00.000Z');
  assert.equal(r.to.toISOString(), '2027-01-01T00:00:00.000Z');
  assert.throws(() => monthRange('2026-1'));
});
