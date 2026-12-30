import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// A buyer joining a seller's staged request goes on every stage. A join that stops after the deal is claimed is
// finished by the next try, instead of leaving the buyer on the deal but off its stages.
const db = new FakeDb();
const base: any = db.client();
let stageWritesFail = false;
const client = { ...base, models: new Proxy(base.models, { get: (t, k) => k === 'Milestone'
  ? { ...t.Milestone, update: async (input: any) => stageWritesFail ? { errors: [{ message: 'temporary' }] } : t.Milestone.update(input) }
  : t[k as string] }) };
(globalThis as any).__fakeClient = client;
const { handler: join } = await import('../functions/join-agreement/handler');

const code = 'STGE-JOIN-TEST';
const call = async (sub: string): Promise<any> => join({ arguments: { shortCode: code }, identity: { sub } } as any, {} as any, () => {});

beforeEach(() => {
  db.tables.clear(); stageWritesFail = false;
  db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Okafor', kycTier: 'PHONE', lifetimeVolume: 0 });
  db.seed('User', { id: 'buyer', firstName: 'Buyer', lastName: 'Bello', kycTier: 'PHONE', lifetimeVolume: 0 });
  db.seed('Agreement', { id: 'a', shortCode: code, initiatorId: 'seller', recipientId: 'seller', initiatorRole: 'RECIPIENT', status: 'AWAITING_FUNDING', amount: 1000, currency: 'NGN',
    disbursementType: 'MILESTONES', participants: ['seller'], recipientAccountNumber: '0123456789', recipientBankCode: '058', description: 'Website' });
  db.seed('Milestone', { id: 'm1', agreementId: 'a', name: 'Design', amount: 600, order: 0, status: 'PENDING', participants: ['seller'] });
  db.seed('Milestone', { id: 'm2', agreementId: 'a', name: 'Build', amount: 400, order: 1, status: 'PENDING', participants: ['seller'] });
});

test('joining puts the buyer on every stage', async () => {
  await call('buyer');
  for (const id of ['m1', 'm2']) assert.deepEqual(db.table('Milestone').get(id)!.participants, ['seller', 'buyer']);
});

test('a join that fails while setting up the stages says so, and the next try finishes it', async () => {
  stageWritesFail = true;
  await assert.rejects(call('buyer'), /JOIN_RETRY_REQUIRED/);
  assert.deepEqual(db.table('Agreement').get('a')!.participants, ['seller', 'buyer'], 'the deal itself was claimed');
  stageWritesFail = false;
  assert.equal(await call('buyer'), 'a');
  for (const id of ['m1', 'm2']) assert.deepEqual(db.table('Milestone').get(id)!.participants, ['seller', 'buyer']);
});
