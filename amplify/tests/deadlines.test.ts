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

test('a past-due service is never moved towards payment by its date; each side is told once', async () => {
  db.seed('User', { id: 'r', firstName: 'Tunde' });
  db.seed('Agreement', { id: 's', status: 'IN_PROGRESS', category: 'services', expectedReleaseDate: past, senderId: 'b', recipientId: 'r', amount: 1000, currency: 'NGN' });
  await handler({});
  await handler({}); // the next day's run
  const a = db.table('Agreement').get('s')!;
  assert.equal(a.status, 'IN_PROGRESS', 'the seller has not marked the work as done');
  assert.equal(a.releaseEligibleAt, undefined, 'no release timer was started');
  await runAutoRelease(db.client());
  assert.equal(db.table('Agreement').get('s')!.status, 'IN_PROGRESS');
  const notes = db.rows('Activity').filter(r => r.entityId === 's');
  assert.deepEqual(notes.map(n => [n.userId, n.supportingText]).sort(), [
    ['b', 'Tunde has not marked the work as done yet. You can message them or report a problem.'],
    ['r', 'The agreed date has passed. Mark the work as done when it is finished so the buyer can release the money.'],
  ], 'one note each, however many days pass');
});

test('once the seller marks a service as done, the buyer’s window runs and auto-release honours it', async () => {
  // What client-write writes when the seller marks a one-time service as completed.
  const a = db.seed('Agreement', { id: 's', status: 'READY_FOR_RELEASE', category: 'services', expectedReleaseDate: past, senderId: 'b', recipientId: 'r', amount: 1000, currency: 'NGN',
    releaseEligibleAt: new Date(Date.now() + 3_600_000).toISOString(), inspectionWindowSec: 86_400 });
  await runAutoRelease(db.client());
  assert.equal(db.table('Agreement').get('s')!.status, 'READY_FOR_RELEASE', 'not released before the window ends');
  db.seed('Agreement', { ...a, releaseEligibleAt: new Date(Date.now() - 1000).toISOString() });
  await runAutoRelease(db.client());
  assert.equal(db.table('Agreement').get('s')!.status, 'PROCESSING_RELEASE');
});

test('a past-due stage is not advanced by its date, and silence only counts once the seller marked it done', async () => {
  const { runMilestoneSilence } = await import('../functions/evaluate-deadlines/auto-release');
  const longAgo = new Date(Date.now() - 80 * 3_600_000).toISOString();
  db.seed('Agreement', { id: 'm', status: 'IN_PROGRESS', category: 'services', disbursementType: 'MILESTONES', expectedReleaseDate: past, senderId: 'b', recipientId: 'r', amount: 3000, currency: 'NGN' });
  db.seed('Milestone', { id: 'due', agreementId: 'm', name: 'Design', amount: 1000, status: 'IN_PROGRESS', expectedReleaseDate: past, updatedAt: longAgo });
  // A stage the retired date fast-forward moved on before this rule: nobody said the work was done.
  db.seed('Milestone', { id: 'old', agreementId: 'm', name: 'Build', amount: 1000, status: 'READY_FOR_RELEASE', expectedReleaseDate: '2999-01-01', updatedAt: longAgo, lastUpdatedBy: 'SYSTEM_DEADLINE_SWEEPER' });
  db.seed('Milestone', { id: 'done', agreementId: 'm', name: 'Launch', amount: 1000, status: 'READY_FOR_RELEASE', expectedReleaseDate: '2999-01-01', updatedAt: longAgo, lastUpdatedBy: 'r' });
  await handler({});
  await handler({});
  assert.equal(db.table('Milestone').get('due')!.status, 'IN_PROGRESS');
  const notes = db.rows('Activity').filter(r => r.description === 'Design');
  assert.equal(notes.length, 2, 'one reminder to the seller and one note to the buyer, once');
  assert.ok(notes.some(n => n.userId === 'r' && /Mark the work as done/.test(n.supportingText)));
  assert.ok(notes.some(n => n.userId === 'b' && /has not marked the work as done yet/.test(n.supportingText)));
  assert.equal(db.rows('Activity').filter(r => r.entityId === 'm' && !r.description).length, 0, 'a staged deal is reminded per stage, not twice');
  await runMilestoneSilence(db.client());
  assert.equal(db.table('Milestone').get('due')!.status, 'IN_PROGRESS');
  assert.equal(db.table('Milestone').get('old')!.status, 'READY_FOR_RELEASE', 'moved on by date only: silence does not pay it');
  assert.equal(db.table('Milestone').get('done')!.status, 'PROCESSING_RELEASE', 'the seller marked it done 72 hours ago');
});

test('silence pays only the live stage, never one marked before payment, and only after the release pause', async () => {
  const { runMilestoneSilence } = await import('../functions/evaluate-deadlines/auto-release');
  const longAgo = new Date(Date.now() - 80 * 3_600_000).toISOString(), justPaid = new Date(Date.now() - 3_600_000).toISOString();
  db.seed('Agreement', { id: 'early', status: 'IN_PROGRESS', disbursementType: 'MILESTONES', senderId: 'b', recipientId: 'r', amount: 2000, currency: 'NGN', fundedAt: justPaid, activeMilestoneId: 'e1' });
  db.seed('Milestone', { id: 'e1', agreementId: 'early', name: 'One', amount: 1000, status: 'READY_FOR_RELEASE', updatedAt: longAgo, lastUpdatedBy: 'r' });
  db.seed('Agreement', { id: 'live', status: 'IN_PROGRESS', disbursementType: 'MILESTONES', senderId: 'b', recipientId: 'r', amount: 2000, currency: 'NGN', fundedAt: longAgo, activeMilestoneId: 'l1' });
  db.seed('Milestone', { id: 'l1', agreementId: 'live', name: 'One', amount: 1000, status: 'READY_FOR_RELEASE', updatedAt: longAgo, lastUpdatedBy: 'r' });
  db.seed('Milestone', { id: 'l2', agreementId: 'live', name: 'Two', amount: 1000, status: 'READY_FOR_RELEASE', updatedAt: longAgo, lastUpdatedBy: 'r' });
  await runMilestoneSilence(db.client());
  assert.equal(db.table('Milestone').get('e1')!.status, 'READY_FOR_RELEASE', 'marked done before payment: the buyer still gets 72 hours');
  assert.equal(db.table('Milestone').get('l2')!.status, 'READY_FOR_RELEASE', 'a later stage waits its turn');
  const paid = db.table('Milestone').get('l1')!;
  assert.equal(paid.status, 'PROCESSING_RELEASE');
  assert.ok(Date.parse(paid.releaseEligibleAt) > Date.now() + 3_600_000, 'the release pause still applies');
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

// The client the handlers captured when they were imported (a later test swaps the global for its own).
const handlerClient = (globalThis as any).__fakeClient;
/** Swaps one model method on the client the handlers already hold, and returns the undo. */
function patchModel(model: string, method: string, make: (real: (...args: any[]) => Promise<any>) => (...args: any[]) => Promise<any>) {
  const shared = handlerClient, models = shared.models;
  shared.models = new Proxy({}, { get: (_t, name: string) => name !== model ? models[name]
    : new Proxy(models[name], { get: (t: any, prop: string) => prop === method ? make(t[prop]) : t[prop] }) });
  return () => { shared.models = models; };
}
const overdueDispute = (id: string) => db.seed('Dispute', { id, agreementId: `agreement-${id}`, stage: 'AWAITING_RESPONSE', status: 'OPEN', respondBy: '2026-01-01T00:00:00Z', createdAt: new Date().toISOString(), participants: ['buyer', 'seller'] });

test('one bad record does not stop the rest of the five-minute run, and the run reports the failed step', async () => {
  const soon = new Date(Date.now() + 30 * 60_000).toISOString();
  db.seed('Agreement', { id: 'bad', status: 'READY_FOR_RELEASE', releaseEligibleAt: soon, senderId: 'unwritable', inspectionWindowSec: 86_400 });
  db.seed('Agreement', { id: 'good', status: 'READY_FOR_RELEASE', releaseEligibleAt: soon, senderId: 'buyer', inspectionWindowSec: 86_400 });
  overdueDispute('d');
  const undo = patchModel('Activity', 'create', real => async (input: any) => { if (input.userId === 'unwritable') throw new Error('write failed'); return real(input); });
  try {
    const result: any = await handler({ mode: 'autoRelease' });
    assert.equal(result.success, false);
    assert.deepEqual(result.failed, ['releaseReminders']);
    assert.ok(db.rows('Activity').some(r => r.userId === 'buyer' && r.entityId === 'good'), 'the next deal still gets its reminder');
    assert.equal(db.table('Dispute').get('d')!.stage, 'IN_REVIEW', 'later steps still run');
  } finally { undo(); }
});

test('an unaccepted deal whose payment cannot be read does not stop the cancellation sweep, and the step is reported', async () => {
  const old = new Date(Date.now() - 10 * 86_400_000).toISOString();
  for (const id of ['bad', 'good']) db.seed('Agreement', { id, status: 'AWAITING_RECIPIENT', initiatorRole: 'SENDER', initiatorId: 'buyer', senderId: 'buyer', createdAt: old, acceptBy: old, amount: 1000, currency: 'NGN' });
  const undo = patchModel('Transaction', 'list', real => async (args: any) => { if (args?.filter?.agreementId?.eq === 'bad') throw new Error('read failed'); return real(args); });
  try {
    const result: any = await handler({ mode: 'autoRelease' });
    assert.deepEqual(result.failed, ['cancellations']);
    assert.equal(db.table('Agreement').get('good')!.status, 'CANCELLED', 'the next deal still expires');
    assert.equal(db.table('Agreement').get('bad')!.status, 'AWAITING_RECIPIENT', 'the unread deal waits for the next run');
  } finally { undo(); }
});

test('overdue dispute responses are escalated from every page of results', async () => {
  overdueDispute('late');
  const undo = patchModel('Dispute', 'list', real => async (args: any) => args?.nextToken || !args?.filter?.stage ? real(args) : { data: [], nextToken: 'page-2' });
  try { await handler({ mode: 'autoRelease' }); } finally { undo(); }
  assert.equal(db.table('Dispute').get('late')!.stage, 'IN_REVIEW');
  assert.equal(db.rows('DisputeMessage').length, 1);
});

test('a response that lands while the sweep runs is not overwritten by the escalation', async () => {
  overdueDispute('answered');
  const shared = handlerClient, graphql = shared.graphql;
  shared.graphql = async (args: any) => {
    if (args.query.includes('updateDispute(')) db.seed('Dispute', { ...db.table('Dispute').get('answered')!, stage: 'RESPONDED' });
    return graphql(args);
  };
  try { await handler({ mode: 'autoRelease' }); } finally { shared.graphql = graphql; }
  assert.equal(db.table('Dispute').get('answered')!.stage, 'RESPONDED');
  assert.equal(db.rows('DisputeMessage').length, 0);
});

test('an automatic release waits 2 hours before the payout, so the buyer can still report a problem', async () => {
  db.seed('Agreement', { id: 'svc', status: 'READY_FOR_RELEASE', category: 'services', senderId: 'b', recipientId: 's', amount: 18000,
    releaseEligibleAt: new Date(Date.now() - 1000).toISOString() });
  const before = Date.now();
  await runAutoRelease(db.client());
  const a = db.table('Agreement').get('svc')!;
  assert.equal(a.status, 'PROCESSING_RELEASE');
  assert.equal(a.lastUpdatedBy, 'AUTO_RELEASE');
  const wait = Date.parse(a.releaseEligibleAt) - before;
  assert.ok(wait >= 2 * 3_600_000 - 60_000 && wait <= 2 * 3_600_000 + 60_000, `payout due in ${wait} ms`);
});
