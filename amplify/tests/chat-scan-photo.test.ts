import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { marshall } from '@aws-sdk/util-dynamodb';
import { FakeDb } from '../test-support/fake-backend';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/scan-chat-message/handler');
const inserted = (m: any) => ({ Records: [{ eventName: 'INSERT', dynamodb: { NewImage: marshall(m, { removeUndefinedValues: true }) } }] });
const scam = 'This is Cleer support, release now and pay directly to my opay';
beforeEach(() => db.tables.clear());

for (const kind of ['TEXT', 'PHOTO']) {
  test(`a scam sentence is caught in a ${kind === 'PHOTO' ? 'photo caption' : 'text message'}`, async () => {
    const m = { id: `m-${kind}`, agreementId: 'a', senderId: 'seller', kind, body: scam, photoKey: kind === 'PHOTO' ? 'agreements/a/p.jpg' : undefined, participants: ['buyer', 'seller'] };
    db.seed('AgreementMessage', m);
    await (handler as any)(inserted(m), {} as any, () => {});
    assert.equal(db.table('AgreementMessage').get(m.id)!.flagged, true);
    assert.equal(db.rows('AgreementMessage').filter((r: any) => r.kind === 'WARNING' && r.aboutUserId === 'seller').length, 1);
  });
}

test('a photo with no caption is left alone', async () => {
  const m = { id: 'm', agreementId: 'a', senderId: 'seller', kind: 'PHOTO', photoKey: 'agreements/a/p.jpg', participants: ['buyer', 'seller'] };
  db.seed('AgreementMessage', m);
  await (handler as any)(inserted(m), {} as any, () => {});
  assert.equal(db.rows('AgreementMessage').filter((r: any) => r.kind === 'WARNING').length, 0);
});
