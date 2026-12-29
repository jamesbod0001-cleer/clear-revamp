import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// A deal's stages are the whole deal, no more and no less, and only people on the deal are on them. Stages are
// written only with their deal (createAgreement), and a draft is checked against its stored stages when published.
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/client-write/handler');
const write = (action: string, input: any, sub = 'buyer') => handler({ identity: { sub }, arguments: { action, input: JSON.stringify(input) } });

function draft(fields: Record<string, unknown> = {}) {
  db.seed('Agreement', { id: 'd', shortCode: 'DRFT-AAAA-BBBB', status: 'DRAFT', initiatorRole: 'SENDER', initiatorId: 'buyer', senderId: 'buyer', participants: ['buyer'],
    amount: 5000, currency: 'NGN', disbursementType: 'MILESTONES', category: 'services', description: 'Website', recipientAccountNumber: 'PENDING', recipientBankCode: 'PENDING',
    createdAt: new Date(Date.now() - 10 * 60_000).toISOString(), ...fields });
}
const stage = (id: string, amount: number, participants = ['buyer']) =>
  db.seed('Milestone', { id, agreementId: 'd', name: id, amount, order: 0, status: 'PENDING', expectedReleaseDate: '2030-01-01', participants });
const publish = () => write('updateAgreement', { id: 'd', status: 'AWAITING_RECIPIENT' });

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', firstName: 'Buyer' });
});

test('a stage cannot be added to a draft on its own', async () => {
  draft();
  await assert.rejects(write('createMilestone', { agreementId: 'd', name: 'Extra', amount: 4000, order: 3, expectedReleaseDate: '2030-01-01' }), /NOT_ALLOWED/);
  assert.equal(db.rows('Milestone').length, 0);
});

test('a draft whose stages do not add up to the total cannot be published', async () => {
  draft(); stage('m1', 2000);
  await assert.rejects(publish(), /MILESTONES_MUST_EQUAL_AMOUNT/);
  stage('m2', 3000); stage('m3', 1000);
  await assert.rejects(publish(), /MILESTONES_MUST_EQUAL_AMOUNT/);
  assert.equal(db.table('Agreement').get('d')!.status, 'DRAFT');
});

test('a draft with someone on a stage who is not on the deal cannot be published', async () => {
  draft(); stage('m1', 2000); stage('m2', 3000, ['buyer', 'stranger']);
  await assert.rejects(publish(), /INVALID_MILESTONES/);
});

test('a one-off draft with stages, or a staged draft with none, cannot be published', async () => {
  draft({ disbursementType: 'ONE_TIME', expectedReleaseDate: '2030-01-01' }); stage('m1', 5000);
  await assert.rejects(publish(), /INVALID_MILESTONES/);
  db.tables.clear(); db.seed('User', { id: 'buyer', firstName: 'Buyer' }); draft();
  await assert.rejects(publish(), /INVALID_MILESTONES/);
});

test('a draft whose stages are the whole deal is published', async () => {
  draft(); stage('m1', 2000); stage('m2', 3000);
  await publish();
  assert.equal(db.table('Agreement').get('d')!.status, 'AWAITING_RECIPIENT');
});
