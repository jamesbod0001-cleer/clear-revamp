import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { assertListingMedia } from '../functions/shared/upload-ownership';
import { checkListingVideo } from '../functions/shared/listing-video';

const db = new FakeDb();
db.seed('User', { id: 'seller', identityId: 'eu-west-1:abc' });
const client = db.client() as any;

test('listing photos must be the seller’s own shop files (older listing uploads still pass)', async () => {
  await assertListingMedia(client, 'seller', ['storefronts/eu-west-1:abc/listing/1.jpg', 'deliveries/eu-west-1:abc/listing/2.jpg']);
  for (const key of ['deliveries/eu-west-1:abc/handover/3.jpg', 'storefronts/eu-west-1:other/1.jpg', 'kyc/eu-west-1:abc/selfie.jpg', 'storefronts/eu-west-1:abc/../x']) {
    await assert.rejects(assertListingMedia(client, 'seller', [key]), /INVALID_MEDIA_KEY/, key);
  }
});

test('a listing video is the seller’s own video file under 30 MB', async () => {
  const key = 'storefronts/eu-west-1:abc/video/1.mp4';
  assert.equal(await checkListingVideo(client, 'seller', key, async () => ({ size: 8_000_000, type: 'video/mp4' })), key);
  assert.equal(await checkListingVideo(client, 'seller', null), null);
  await assert.rejects(checkListingVideo(client, 'seller', key, async () => ({ size: 80_000_000, type: 'video/mp4' })), /VIDEO_TOO_LARGE/);
  await assert.rejects(checkListingVideo(client, 'seller', key, async () => ({ size: 1000, type: 'image/jpeg' })), /INVALID_VIDEO/);
  await assert.rejects(checkListingVideo(client, 'seller', key, async () => null), /VIDEO_NOT_FOUND/);
  assert.equal(await checkListingVideo(client, 'seller', key, async () => ({ size: 1000, type: 'binary/octet-stream' })), key, 'web uploads without a type pass on a video file name');
  await assert.rejects(checkListingVideo(client, 'seller', 'storefronts/eu-west-1:abc/video/1.exe', async () => ({ size: 1000, type: 'binary/octet-stream' })), /INVALID_VIDEO/);
  await assert.rejects(checkListingVideo(client, 'seller', 'deliveries/eu-west-1:abc/v.mp4', async () => ({ size: 1, type: 'video/mp4' })), /INVALID_MEDIA_KEY/);
});
