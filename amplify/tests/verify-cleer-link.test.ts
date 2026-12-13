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

test('store views count each open of a live shop page, apart from badge visits', async () => {
  db.seed('Storefront', { id: 'view-shop', handle: 'view-demo', ownerId: 'seller', status: 'LIVE', views: null });
  const open = async () => JSON.parse((await handler({ arguments: { kind: 'storeView', params: { handle: 'view-demo' } } }))!);
  assert.deepEqual(await Promise.all([open(), open(), open()]), [{ recorded: true }, { recorded: true }, { recorded: true }]);
  assert.equal(db.table('Storefront').get('view-shop')?.views, 3);
  assert.equal(db.table('Storefront').get('view-shop')?.badgeVisits, undefined);
  db.seed('Storefront', { ...db.table('Storefront').get('view-shop')!, status: 'SUSPENDED' });
  assert.deepEqual(await open(), { recorded: false });
  assert.equal(db.table('Storefront').get('view-shop')?.views, 3);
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
  db.seed('Agreement', {
    id: 'a', shortCode: 'ABCD-EFGH-JKLM', initiatorId: 'seller', status: 'IN_PROGRESS',
    activeShipmentId: 'rider-shipment',
  });
  db.seed('Shipment', {
    id: 'rider-shipment', agreementId: 'a', method: 'RIDER', status: 'BOOKED',
  });
  db.seed('PaymentLink', { id: 'p', ownerId: 'seller', handle: 'ada', slug: 'fabric-abc', active: true });
  db.seed('Storefront', { id: 's', ownerId: 'seller', handle: 'ada', status: 'PAUSED' });
  const check = async (url: string) => JSON.parse((await handler({ arguments: { kind: 'verifyLink', params: { url } } }))!);

  const invite = await check(`https://${host}/a/ABCD-EFGH-JKLM?action=review`);
  assert.equal(invite.status, 'GENUINE');
  assert.equal(invite.creatorFirstName, 'Ada');
  assert.equal((await check(`https://${host}/pod/ABCD-EFGH-JKLM`)).status, 'GENUINE');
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
  db.seed('Shipment', { id: 'rider-shipment', agreementId: 'a', method: 'RIDER', status: 'CANCELLED' });
  assert.equal((await check(`${host}/pod/ABCD-EFGH-JKLM`)).status, 'REVOKED');
  db.seed('Shipment', { id: 'rider-shipment', agreementId: 'a', method: 'COURIER', status: 'BOOKED' });
  assert.equal((await check(`${host}/pod/ABCD-EFGH-JKLM`)).status, 'NOT_FOUND');
  db.seed('Shipment', { id: 'rider-shipment', agreementId: 'other', method: 'RIDER', status: 'BOOKED' });
  assert.equal((await check(`${host}/pod/ABCD-EFGH-JKLM`)).status, 'NOT_FOUND');
  db.seed('Agreement', {
    id: 'a', shortCode: 'ABCD-EFGH-JKLM', initiatorId: 'seller', status: 'DISPUTED',
    activeShipmentId: 'rider-shipment',
  });
  db.seed('Shipment', { id: 'rider-shipment', agreementId: 'a', method: 'RIDER', status: 'BOOKED' });
  assert.equal((await check(`${host}/pod/ABCD-EFGH-JKLM`)).status, 'REVOKED');
  for (const status of ['AWAITING_FUNDING', 'RELEASED', 'CANCELLED']) {
    db.seed('Agreement', {
      id: 'a', shortCode: 'ABCD-EFGH-JKLM', initiatorId: 'seller', status,
      activeShipmentId: 'rider-shipment',
    });
    assert.equal((await check(`${host}/pod/ABCD-EFGH-JKLM`)).status, 'REVOKED');
  }
  db.seed('Agreement', {
    id: 'a', shortCode: 'ABCD-EFGH-JKLM', initiatorId: 'seller', status: 'IN_PROGRESS',
  });
  assert.equal((await check(`${host}/pod/ABCD-EFGH-JKLM`)).status, 'NOT_FOUND');
  db.seed('Agreement', {
    id: 'a', shortCode: 'ABCD-EFGH-JKLM', initiatorId: 'seller', status: 'IN_PROGRESS',
    activeShipmentId: 'rider-shipment',
  });
  db.seed('Shipment', { id: 'rider-shipment', agreementId: 'a', method: 'RIDER', status: 'CREATED' });
  assert.equal((await check(`${host}/pod/ABCD-EFGH-JKLM`)).status, 'REVOKED');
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
  assert.deepEqual(Object.keys(active.profile).sort(), ['active', 'business', 'completed', 'level', 'name', 'rating', 'ratings', 'sellerLevel', 'trust', 'verified']);
  assert.equal(active.card, null, 'a shop page view does not work out the seller card figures');
  const withCard = JSON.parse((await handler({ arguments: { kind: 'sellerProfile', params: { handle: 'verified-seller', card: true } } }))!);
  assert.deepEqual(withCard.card, { disputedPercent: null, avgDeliveryDays: null });
  db.seed('User', { ...user, accountStatus: 'FROZEN' });
  const restricted = await call();
  assert.equal(restricted.available, false);
  assert.equal(restricted.profile.verified, false);
  assert.equal(restricted.profile.business, null);
});

test('Verify a link knows trusted-person (/t/) and invite (/r/) links without telling whose they are', async (t) => {
  const { createHash } = await import('node:crypto');
  const host = 'cleerpayments.com';
  const oldBase = process.env.PUBLIC_WEB_BASE;
  process.env.PUBLIC_WEB_BASE = `https://${host}`;
  t.after(() => {
    if (oldBase == null) delete process.env.PUBLIC_WEB_BASE;
    else process.env.PUBLIC_WEB_BASE = oldBase;
  });
  const check = async (url: string) => JSON.parse((await handler({ arguments: { kind: 'verifyLink', params: { url } } }))!);
  const token = 'Abc_def-123456789XYZabcd';
  const tokenHash = createHash('sha256').update(token).digest('hex');
  const future = new Date(Date.now() + 86_400_000).toISOString();
  db.seed('Agreement', { id: 'tp-deal', shortCode: 'TPDL-0000-0000', initiatorId: 'buyer', status: 'IN_PROGRESS', trustedPersonId: 'tp-1' });
  db.seed('TrustedPerson', { id: 'tp-1', agreementId: 'tp-deal', ownerId: 'buyer', name: 'Mama Ngozi', phoneE164: '+2348011111111', tokenHash, status: 'INVITED', linkExpiresAt: future, createdAt: '2026-12-01T10:00:00.000Z' });

  const genuine = await check(`https://${host}/t/${token}`);
  assert.equal(genuine.status, 'GENUINE');
  assert.deepEqual(Object.keys(genuine).sort(), ['createdAt', 'status'], 'no name, phone or deal details');
  assert.equal((await check(`https://${host}/t/${token}x`)).status, 'NOT_FOUND');
  assert.equal((await check(`https://${host}/t/short`)).status, 'NOT_CLEER');
  db.seed('TrustedPerson', { ...db.table('TrustedPerson').get('tp-1')!, linkExpiresAt: new Date(Date.now() - 1000).toISOString() });
  assert.equal((await check(`${host}/t/${token}`)).status, 'EXPIRED');
  db.seed('TrustedPerson', { ...db.table('TrustedPerson').get('tp-1')!, linkExpiresAt: future, status: 'REVOKED' });
  assert.equal((await check(`${host}/t/${token}`)).status, 'REVOKED');
  db.seed('TrustedPerson', { ...db.table('TrustedPerson').get('tp-1')!, status: 'INVITED' });
  db.seed('Agreement', { id: 'tp-deal', shortCode: 'TPDL-0000-0000', initiatorId: 'buyer', status: 'IN_PROGRESS', trustedPersonId: 'someone-else' });
  assert.equal((await check(`${host}/t/${token}`)).status, 'REVOKED', 'a replaced trusted person’s old link no longer works');

  db.seed('User', { id: 'inviter', firstName: 'Tunde', referralCode: 'TUNDE8K2' });
  const invite = await check(`https://${host}/r/tunde8k2`);
  assert.deepEqual(invite, { status: 'GENUINE' });
  assert.equal((await check(`https://${host}/r/NOPE1234`)).status, 'NOT_FOUND');
  db.seed('User', { id: 'inviter', firstName: 'Tunde', referralCode: 'TUNDE8K2', accountStatus: 'CLOSED' });
  assert.equal((await check(`https://${host}/r/TUNDE8K2`)).status, 'REVOKED');
  assert.equal((await check(`https://evil.example/r/TUNDE8K2`)).status, 'NOT_CLEER');
});
