import test from 'node:test';
import assert from 'node:assert/strict';
import { marshall } from '@aws-sdk/util-dynamodb';
import { FakeDb } from '../test-support/fake-backend';

const db = new FakeDb();
const client: any = db.client();
(globalThis as any).__fakeClient = client;
const { handler } = await import('../functions/sync-milestone-to-agreement/handler');

test('the active milestone is found even when the deal\'s milestones are not on the first page read', async () => {
  db.seed('Agreement', { id: 'a', status: 'IN_PROGRESS' });
  db.seed('Milestone', { id: 'm1', agreementId: 'a', order: 0, status: 'RELEASED', name: 'Design', amount: 400 });
  const m2 = db.seed('Milestone', { id: 'm2', agreementId: 'a', order: 1, status: 'IN_PROGRESS', name: 'Build', amount: 600 });
  const models = client.models;
  // A filtered list reads one scan page at a time: the first page can hold none of this deal's rows.
  client.models = new Proxy({}, { get: (_t, name: string) => name !== 'Milestone' ? models[name]
    : new Proxy(models[name], { get: (t: any, prop: string) => prop !== 'list' ? t[prop]
      : async (args: any) => args?.nextToken ? t.list(args) : { data: [], nextToken: 'page-2' } }) });
  const out: any = await handler({ Records: [{ eventName: 'MODIFY', eventID: 'e', dynamodb: { SequenceNumber: '1',
    OldImage: marshall({ ...m2, status: 'PENDING' }), NewImage: marshall(m2) } }] } as any, {} as any, () => {});
  assert.deepEqual(out.batchItemFailures, []);
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.activeMilestoneId, 'm2');
  assert.equal(a.activeMilestoneStatus, 'IN_PROGRESS');
  assert.equal(a.activeMilestoneAmount, 600);
});
