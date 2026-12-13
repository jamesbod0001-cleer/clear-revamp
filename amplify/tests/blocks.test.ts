// Run: npx tsx --test amplify/tests/blocks.test.ts
// Report and block: Tunde blocks "Adaeze" from the deal chat where she posed as Cleer support.
import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { assertNotBlocked, blockPerson, blockedEitherWay, dropBlockedMessage, myBlocks, unblockPerson } from '../functions/shared/blocks';

const db = new FakeDb();
const client = db.client();

beforeEach(() => {
  db.tables.clear();
  db.seed('Agreement', { id: 'a', senderId: 'tunde', recipientId: 'adaeze', participants: ['tunde', 'adaeze'], amount: 450000, status: 'FUNDED' });
  db.seed('User', { id: 'adaeze', firstName: 'Adaeze', lastName: 'Okafor' });
});

test('blocking the other person on a deal, once, and listing it', async () => {
  assert.deepEqual(await blockPerson(client, 'tunde', { agreementId: 'a' }), { ok: true, blocked: true });
  assert.deepEqual(await blockPerson(client, 'tunde', { agreementId: 'a' }), { ok: true, blocked: true });
  assert.equal(db.rows('UserBlock').length, 1);
  assert.deepEqual((await myBlocks(client, 'tunde')).blocks.map(b => [b.userId, b.name]), [['adaeze', 'Adaeze Okafor']]);
  assert.equal(await blockedEitherWay(client, 'adaeze', 'tunde'), true, 'it works both ways');
});

test('no new deal either way, and the words never say who blocked whom', async () => {
  await blockPerson(client, 'tunde', { agreementId: 'a' });
  await assert.rejects(assertNotBlocked(client, 'adaeze', 'tunde'), (e: any) => /BLOCKED/.test(e.message) && !/blocked you/i.test(e.message));
  await assert.rejects(assertNotBlocked(client, 'tunde', 'adaeze'), /BLOCKED/);
  await assertNotBlocked(client, 'tunde', 'someone-else');
});

test('chat between them is removed as it arrives; Cleer’s own messages stay', async () => {
  await blockPerson(client, 'tunde', { agreementId: 'a' });
  db.seed('AgreementMessage', { id: 'm1', agreementId: 'a', senderId: 'adaeze', participants: ['tunde', 'adaeze'], kind: 'TEXT', body: 'Pay me on OPay' });
  db.seed('AgreementMessage', { id: 'm2', agreementId: 'a', senderId: 'SYSTEM', participants: ['tunde', 'adaeze'], kind: 'WARNING', body: 'Warning' });
  assert.equal(await dropBlockedMessage(client, { id: 'm1', senderId: 'adaeze', participants: ['tunde', 'adaeze'] }), true);
  assert.equal(await dropBlockedMessage(client, { id: 'm2', senderId: 'SYSTEM', participants: ['tunde', 'adaeze'] }), false);
  assert.deepEqual(db.rows('AgreementMessage').map(m => m.id), ['m2']);
});

test('only someone on the deal, and unblock undoes it', async () => {
  await assert.rejects(blockPerson(client, 'stranger', { agreementId: 'a' }), /NOT_FOUND/);
  await assert.rejects(blockPerson(client, 'tunde', { agreementId: 'a', userId: 'stranger' }), /NOT_FOUND/);
  await assert.rejects(blockPerson(client, 'tunde', {}), /INVALID/);
  await blockPerson(client, 'tunde', { agreementId: 'a' });
  await unblockPerson(client, 'tunde', { userId: 'adaeze' });
  assert.equal(await blockedEitherWay(client, 'tunde', 'adaeze'), false);
});
