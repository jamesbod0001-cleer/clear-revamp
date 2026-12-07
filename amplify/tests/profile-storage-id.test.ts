import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/client-write/handler');
const theirs = 'eu-west-1:11111111-1111-4111-8111-111111111111', fresh = 'eu-west-1:22222222-2222-4222-8222-222222222222';
const sync = (sub: string, identityId: string) => handler({
  identity: { sub, claims: { sub, phone_number: '+2348030000001', phone_number_verified: true, given_name: 'Ada', family_name: 'Obi' } },
  arguments: { action: 'syncProfile', input: JSON.stringify({ identityId }) },
});
beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'victim', firstName: 'Kemi', identityId: theirs });
});

test('a new account cannot take the storage id that another account already holds', async () => {
  await assert.rejects(sync('newcomer', theirs), /INVALID_IDENTITY/);
  assert.equal(db.table('User').has('newcomer'), false);
});

test('a new account with its own storage id is created, and signing in again changes nothing', async () => {
  const profile = JSON.parse(await sync('newcomer', fresh));
  assert.equal(profile.identityId, fresh);
  assert.equal(JSON.parse(await sync('newcomer', theirs)).identityId, fresh);
});

test('a deal photo in one party’s own folder opens for the other party, and for nobody else', async () => {
  const { partyUploadForDeal } = await import('../functions/shared/proof-access');
  db.seed('User', { id: 'buyer', identityId: fresh });
  db.seed('User', { id: 'outsider', identityId: 'eu-west-1:33333333-3333-4333-8333-333333333333' });
  db.seed('Agreement', { id: 'deal', participants: ['victim', 'buyer'] });
  const key = `deliveries/${theirs}/deal/packaging/1.jpg`;
  assert.equal(await partyUploadForDeal(db.client(), key, 'buyer'), true);
  assert.equal(await partyUploadForDeal(db.client(), key, 'outsider'), false);
  // A file in an outsider's folder that merely names the deal is not the deal's file.
  assert.equal(await partyUploadForDeal(db.client(), 'deliveries/eu-west-1:33333333-3333-4333-8333-333333333333/deal/x.jpg', 'buyer'), false);
  assert.equal(await partyUploadForDeal(db.client(), `deliveries/${theirs}/packing-video/1.mp4`, 'buyer'), false);
});
