import test from 'node:test';
import assert from 'node:assert/strict';
import { cleanShopName, instagramHandle, nameChange } from './shop-details';
import { assertShopLogo } from './upload-ownership';

const DAY = 86_400_000;
const t0 = '2026-12-14T09:00:00.000Z';
const later = (days: number) => new Date(Date.parse(t0) + days * DAY).toISOString();

test('a shop name is tidied and loses phone numbers and links', () => {
  assert.equal(cleanShopName('  Kemi  Hair 0803 123 4567 '), 'Kemi Hair');
  assert.equal(cleanShopName('Zainab’s Hair Palace'), 'Zainab’s Hair Palace');
});

test('a shop name must be 3 to 40 characters', () => {
  assert.throws(() => cleanShopName('ab'), /INVALID_NAME/);
  assert.throws(() => cleanShopName('x'.repeat(41)), /INVALID_NAME/);
  assert.throws(() => cleanShopName(null), /INVALID_NAME/);
  assert.throws(() => cleanShopName('08031234567'), /INVALID_NAME/);
  assert.equal(cleanShopName('x'.repeat(40)).length, 40);
});

test('the same name is not a change', () => {
  assert.equal(nameChange({ name: 'Kemi Hair', nameChangedAt: t0 }, 'Kemi Hair', later(1)).changed, false);
});

test('the first name change is allowed and starts the 30-day wait', () => {
  const r = nameChange({ name: 'Kemi Hair' }, 'Kemi Hair Palace', t0);
  assert.deepEqual(r, { changed: true, nextAllowedAt: later(30) });
});

test('a second change waits 30 days', () => {
  assert.throws(() => nameChange({ name: 'Kemi Hair', nameChangedAt: t0 }, 'Kemi Wigs', later(29)), /NAME_CHANGE_WAIT\|You can change your shop name again on 13 January/);
  assert.equal(nameChange({ name: 'Kemi Hair', nameChangedAt: t0 }, 'Kemi Wigs', later(30)).changed, true);
});

test('an Instagram name is accepted typed, with @ or as a link', () => {
  assert.equal(instagramHandle('@kemi.hair'), 'kemi.hair');
  assert.equal(instagramHandle('https://www.instagram.com/kemi_hair/?hl=en'), 'kemi_hair');
  assert.equal(instagramHandle(''), null);
  assert.throws(() => instagramHandle('kemi hair!'), /INVALID_INSTAGRAM/);
});

const client = { models: { User: { get: async () => ({ data: { identityId: 'eu-west-1:me' } }) } } };

test('a shop picture must be the seller’s own upload', async () => {
  assert.deepEqual(await assertShopLogo(client, 'me', { key: 'storefronts/eu-west-1:me/logo/1.jpg', width: 400, height: 400, extra: 'x' }),
    { key: 'storefronts/eu-west-1:me/logo/1.jpg', width: 400, height: 400 });
  assert.equal(await assertShopLogo(client, 'me', null), null);
  await assert.rejects(assertShopLogo(client, 'me', { key: 'storefronts/eu-west-1:other/logo/1.jpg' }), /INVALID_MEDIA_KEY/);
  await assert.rejects(assertShopLogo(client, 'me', { key: 'storefronts/eu-west-1:me/../x.jpg' }), /INVALID_MEDIA_KEY/);
  await assert.rejects(assertShopLogo(client, 'me', 'storefronts/eu-west-1:me/logo/1.jpg'), /INVALID_MEDIA_KEY/);
});
