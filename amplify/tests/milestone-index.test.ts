import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { settlePayout } = await import('../functions/shared/payment-settlement');

/** A client whose milestonesByAgreement index answers from a copy taken earlier: the index lagging a write. */
function laggingIndex(snapshot: any[]) {
  const c: any = db.client(), models: any = c.models;
  c.models = new Proxy({}, { get: (_t, name: string) => name !== 'Milestone' ? models[name]
    : new Proxy(models[name], { get: (t: any, prop: string) => prop === 'milestonesByAgreement'
      ? async () => ({ data: snapshot.map(r => ({ ...r })), nextToken: null }) : t[prop] }) });
  return c;
}

test('the last stage’s payout confirmed releases the deal, even while the index still shows the stage releasing', async () => {
  db.tables.clear();
  db.seed('Agreement', { id: 'deal', status: 'IN_PROGRESS', disbursementType: 'MILESTONES', participants: ['buyer', 'seller'] });
  db.seed('Milestone', { id: 'm1', agreementId: 'deal', order: 0, status: 'RELEASED', amount: 500 });
  db.seed('Milestone', { id: 'm2', agreementId: 'deal', order: 1, status: 'PROCESSING_RELEASE', amount: 500 });
  db.seed('Payout', { id: 'p2', agreementId: 'deal', milestoneId: 'm2', status: 'PENDING', amount: 500, reference: 'p2' });
  const stale = db.rows('Milestone').map(r => ({ ...r })); // read before m2 is marked released
  await settlePayout(laggingIndex(stale), 'p2');
  assert.equal(db.table('Milestone').get('m2')!.status, 'RELEASED');
  assert.equal(db.table('Agreement').get('deal')!.status, 'RELEASED');
});

test('a middle stage’s payout confirmed starts the next stage, read through the index', async () => {
  db.tables.clear();
  db.seed('Agreement', { id: 'deal', status: 'IN_PROGRESS', disbursementType: 'MILESTONES', participants: ['buyer', 'seller'] });
  db.seed('Milestone', { id: 'm1', agreementId: 'deal', order: 0, status: 'PROCESSING_RELEASE', amount: 500 });
  db.seed('Milestone', { id: 'm2', agreementId: 'deal', order: 1, status: 'PENDING', amount: 500 });
  db.seed('Payout', { id: 'p1', agreementId: 'deal', milestoneId: 'm1', status: 'PENDING', amount: 500, reference: 'p1' });
  await settlePayout(laggingIndex(db.rows('Milestone').map(r => ({ ...r }))), 'p1');
  assert.equal(db.table('Milestone').get('m1')!.status, 'RELEASED');
  assert.equal(db.table('Milestone').get('m2')!.status, 'IN_PROGRESS');
  assert.equal(db.table('Agreement').get('deal')!.status, 'IN_PROGRESS');
});
