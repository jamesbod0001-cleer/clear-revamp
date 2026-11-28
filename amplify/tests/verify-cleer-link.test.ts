import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/public-lookup/handler');

test('badge visits count concurrent opens of a live shop and ignore a paused shop', async () => {
  db.seed('Storefront', { id: 'badge-shop', handle: 'badge-demo', ownerId: 'seller', status: 'LIVE' });
  const open = async () => JSON.parse((await handler({
    arguments: { kind: 'badgeVisit', params: { handle: 'badge-demo' } },
  }))!);
  assert.deepEqual(await Promise.all([open(), open()]), [{ recorded: true }, { recorded: true }]);
  const shop = db.table('Storefront').get('badge-shop')!;
  assert.equal(shop.badgeVisits, 2);
  db.seed('Storefront', { ...shop, status: 'PAUSED' });
  assert.deepEqual(await open(), { recorded: false });
  assert.equal(db.table('Storefront').get('badge-shop')?.badgeVisits, 2);
});

test('Scam Shield checks exact Cleer destinations and their recorded status', async (t) => {
  const host = 'cleerpayments.com';
  const oldBase = process.env.PUBLIC_WEB_BASE;
  process.env.PUBLIC_WEB_BASE = `https://${host}`;
  t.after(() => {
    if (oldBase == null) delete process.env.PUBLIC_WEB_BASE;
    else process.env.PUBLIC_WEB_BASE = oldBase;
  });
  db.seed('User', { id: 'seller', firstName: 'Ada' });
  db.seed('Agreement', { id: 'a', shortCode: 'ABCD-EFGH-JKLM', initiatorId: 'seller', status: 'AWAITING_RECIPIENT' });
  db.seed('PaymentLink', { id: 'p', ownerId: 'seller', handle: 'ada', slug: 'fabric-abc', active: true });
  db.seed('Storefront', { id: 's', ownerId: 'seller', handle: 'ada', status: 'PAUSED' });
  const check = async (url: string) => JSON.parse((await handler({ arguments: { kind: 'verifyLink', params: { url } } }))!);

  const invite = await check(`https://${host}/a/ABCD-EFGH-JKLM?action=review`);
  assert.equal(invite.status, 'GENUINE');
  assert.equal(invite.creatorFirstName, 'Ada');
  assert.equal((await check(`${host}/p/ada/fabric-abc`)).status, 'GENUINE');
  assert.equal((await check(`https://${host}/s/ada`)).status, 'REVOKED');

  for (const url of [
    `http://${host}/p/ada/fabric-abc`,
    `https://${host}.example.com/p/ada/fabric-abc`,
    `https://example.com@${host}/p/ada/fabric-abc`,
    `https://${host}/p/ada/fabric-abc/extra`,
    `https://${host}/s/wrong/../ada`,
  ]) assert.equal((await check(url)).status, 'NOT_CLEER');
  assert.equal((await check(`https://${host}/a/MISSING`)).status, 'NOT_FOUND');
  db.seed('User', { id: 'seller', firstName: 'Ada', kycTier: 'NIN', accountStatus: 'FROZEN' });
  assert.equal((await check(`${host}/p/ada/fabric-abc`)).status, 'REVOKED');
});

test('public seller profiles expose a limited projection and remove a suspended seller’s verification', async () => {
  db.seed('Storefront', { id: 'verified-store', handle: 'verified-seller', ownerId: 'private-seller', status: 'LIVE' });
  const user = { id: 'private-seller', legalFirstName: 'Ada', legalLastName: 'Okoro', kycTier: 'BUSINESS', accountStatus: 'ACTIVE',
    businessName: 'Ada Store', completedCount: 6, phoneNumber: '+2348000000000', ninHash: 'private',
    email: 'private@example.com', createdAt: '2026-01-01T12:00:00.000Z' };
  db.seed('User', user);
  const call = async () => JSON.parse((await handler({ arguments: { kind: 'sellerProfile', params: { handle: 'verified-seller' } } }))!);
  const active = await call();
  assert.equal(active.available, true);
  assert.equal(active.profile.level, 'BUSINESS');
  assert.equal(active.profile.name, 'Ada O.');
  assert.deepEqual(Object.keys(active.profile).sort(), ['active', 'business', 'completed', 'level', 'name', 'trust', 'verified']);
  db.seed('User', { ...user, accountStatus: 'FROZEN' });
  const restricted = await call();
  assert.equal(restricted.available, false);
  assert.equal(restricted.profile.verified, false);
  assert.equal(restricted.profile.business, null);
});
