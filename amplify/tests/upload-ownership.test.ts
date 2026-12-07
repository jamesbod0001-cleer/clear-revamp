import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { assertOwnUploads } from '../functions/shared/upload-ownership';

test('attachments accept the caller storage identity and reject cross-account or malformed keys', async () => {
 const db = new FakeDb(); db.seed('User', {id:'buyer',identityId:'eu-west-1:example'});
 const client = db.client();
 await assertOwnUploads(client,'buyer','disputes',['disputes/eu-west-1:example/deal/photo.jpg']);
 await assertOwnUploads(client,'buyer','deliveries',['deliveries/eu-west-1:example/deal/packing.jpg']);
 for (const key of ['disputes/another-user/deal/photo.jpg','deliveries/eu-west-1:example/deal/photo.jpg','disputes/eu-west-1:example/../other/photo.jpg','disputes/eu-west-1:example/a\\b','disputes/eu-west-1:example/a\u0000b']) {
  await assert.rejects(assertOwnUploads(client,'buyer','disputes',[key]),/INVALID_MEDIA_KEY/);
 }
 await assert.rejects(assertOwnUploads(client,'buyer','disputes','bad'),/INVALID_MEDIA_KEY/);
 await assert.rejects(assertOwnUploads(client,'missing','disputes',['disputes/unknown/a']),/NOT_FOUND/);
});
