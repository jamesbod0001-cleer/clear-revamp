// Run: npx tsx --test amplify/tests/release-pause.test.ts
// Edge-Del-Late made true: every release, automatic too, waits 2 hours, and the buyer can report a problem in that time.
import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { RULES } from '../functions/shared/rules';
import { releasePauseOpen } from '../functions/shared/release-pause';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/dispute-action/handler');
const report = (sub = 'tunde', agreementId = 'a') =>
  Promise.resolve(handler({ identity: { sub }, arguments: { disputeId: 'new', action: 'open',
    payload: JSON.stringify({ agreementId, reason: 'NOT_AS_DESCRIBED', description: 'The screen has a crack that was not in the photos.' }) } } as any, {} as any, () => {}))
    .then(r => JSON.parse(r as string));
const inMs = (ms: number) => new Date(Date.now() + ms).toISOString();
const H = 3_600_000;

// Tunde bought Adaeze's iPhone 13 for ₦450,000. His check time ended and the money was released automatically.
const deal = (over: Record<string, unknown> = {}) => ({
  id: 'a', senderId: 'tunde', recipientId: 'adaeze', participants: ['tunde', 'adaeze'], amount: 450000, disbursementType: 'ONE_TIME',
  category: 'physical_goods', status: 'PROCESSING_RELEASE', lastUpdatedBy: 'AUTO_RELEASE', releaseEligibleAt: inMs(RULES.release.coolOffMs - 5 * 60_000), ...over,
});

beforeEach(() => db.tables.clear());

test('the pause after a release is 2 hours, and closes 10 minutes before the payout is due', () => {
  assert.equal(RULES.release.coolOffMs, 2 * H);
  const now = Date.now();
  assert.equal(releasePauseOpen(deal(), now), true);
  assert.equal(releasePauseOpen(deal({ releaseEligibleAt: inMs(11 * 60_000) }), now), true);
  assert.equal(releasePauseOpen(deal({ releaseEligibleAt: inMs(9 * 60_000) }), now), false, 'too close to the payout');
  assert.equal(releasePauseOpen(deal({ releaseEligibleAt: inMs(-60_000) }), now), false, 'the payout is due');
  assert.equal(releasePauseOpen(deal({ disbursementType: 'MILESTONES' }), now), false, 'paid in stages: the pause is per milestone');
  assert.equal(releasePauseOpen(deal({ status: 'READY_FOR_RELEASE' }), now), false);
});

test('in the pause, the buyer reports a problem and the money is held again', async () => {
  db.seed('Agreement', deal());
  const d = await report();
  assert.equal(d.status, 'OPEN');
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.status, 'DISPUTED');
  assert.equal(a.autoReleaseBlocked, true);
  assert.equal(a.preDisputeStatus, 'PROCESSING_RELEASE');
});

test('the seller cannot use the pause to open a case on their own payout', async () => {
  db.seed('Agreement', deal());
  await assert.rejects(report('adaeze'), /NOT_DISPUTABLE/);
  assert.equal(db.table('Agreement').get('a')!.status, 'PROCESSING_RELEASE');
});

test('once the pause has ended, or a payout has started, the money cannot be pulled back', async () => {
  db.seed('Agreement', deal({ releaseEligibleAt: inMs(5 * 60_000) }));
  await assert.rejects(report(), /NOT_DISPUTABLE.*time to report a problem/);
  db.tables.clear();
  db.seed('Agreement', deal());
  db.seed('Payout', { id: 'p1', agreementId: 'a', status: 'PENDING', amount: 450000 });
  await assert.rejects(report(), /NOT_DISPUTABLE/);
  assert.equal(db.table('Agreement').get('a')!.status, 'PROCESSING_RELEASE');
});

test('withdrawing the report puts the payout back on its original time, never sooner', async () => {
  db.seed('Agreement', deal());
  const due = db.table('Agreement').get('a')!.releaseEligibleAt;
  const d = await report();
  await Promise.resolve(handler({ identity: { sub: 'tunde' }, arguments: { disputeId: d.id, action: 'withdraw', payload: '{}' } } as any, {} as any, () => {}));
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.status, 'PROCESSING_RELEASE');
  assert.equal(a.releaseEligibleAt, due);
});
