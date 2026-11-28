import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/evaluate-deadlines/handler');
const { runAutoRelease } = await import('../functions/evaluate-deadlines/auto-release');
const past = '2026-01-01';

beforeEach(() => { db.tables.clear(); });

test('auto-release cannot overwrite a deadline extended after the sweep read it', async () => {
  db.seed('Agreement', { id: 'a', status: 'READY_FOR_RELEASE', releaseEligibleAt: new Date(Date.now() - 1000).toISOString() });
  const later = new Date(Date.now() + 86_400_000).toISOString();
  const real = db.client();
  await runAutoRelease({
    ...real,
    graphql: async (args: any) => {
      db.seed('Agreement', { ...db.table('Agreement').get('a'), releaseEligibleAt: later });
      return real.graphql(args);
    },
  });
  assert.equal(db.table('Agreement').get('a')?.status, 'READY_FOR_RELEASE');
  assert.equal(db.table('Agreement').get('a')?.releaseEligibleAt, later);
});

test('a past-due service starts a real review window, which auto-release then honours', async () => {
  db.seed('Agreement', { id: 's', status: 'IN_PROGRESS', category: 'services', expectedReleaseDate: past, senderId: 'b', recipientId: 'r', amount: 1000, currency: 'NGN' });
  await handler({});
  const a = db.table('Agreement').get('s')!;
  assert.equal(a.status, 'READY_FOR_RELEASE');
  assert.ok(Date.parse(a.releaseEligibleAt) > Date.now(), 'the buyer gets a window before release');
  await runAutoRelease(db.client());
  assert.equal(db.table('Agreement').get('s')!.status, 'READY_FOR_RELEASE', 'not released before the window ends');
  db.seed('Agreement', { ...a, releaseEligibleAt: new Date(Date.now() - 1000).toISOString() });
  await runAutoRelease(db.client());
  assert.equal(db.table('Agreement').get('s')!.status, 'PROCESSING_RELEASE');
});

test('past-due physical goods are never advanced towards payment by date alone', async () => {
  db.seed('Agreement', { id: 'g', status: 'IN_PROGRESS', category: 'physical_goods', expectedReleaseDate: past, senderId: 'b', recipientId: 'r', amount: 1000, currency: 'NGN' });
  await handler({});
  assert.equal(db.table('Agreement').get('g')!.status, 'IN_PROGRESS');
  assert.ok(db.rows('Activity').some(r => r.userId === 'b'));
});

test('a dispute opened meanwhile is not overwritten by the sweep', async () => {
  db.seed('Agreement', { id: 's', status: 'IN_PROGRESS', category: 'services', expectedReleaseDate: past, senderId: 'b', recipientId: 'r', amount: 1000, currency: 'NGN' });
  const real = db.client();
  const racing = { ...real, graphql: async (args: any) => { if (args.query.includes('updateAgreement(')) db.seed('Agreement', { ...db.table('Agreement').get('s')!, status: 'DISPUTED' }); return real.graphql(args); } };
  (globalThis as any).__fakeClient = racing;
  try {
    const { moveAgreement } = await import('../functions/shared/agreement-state');
    assert.equal(await moveAgreement(racing, db.table('Agreement').get('s') as any, 'READY_FOR_RELEASE', {}, 'SWEEP'), false);
    assert.equal(db.table('Agreement').get('s')!.status, 'DISPUTED');
  } finally { (globalThis as any).__fakeClient = real; }
});
