import assert from 'node:assert/strict';
import test from 'node:test';
import { parseSubject, scamCheck, sellerMatch, storefrontLinkHandle } from './scam-shield';

test('Trust-Verify: a Cleer shop link is read as its handle; other hosts and look-alikes are not', () => {
  assert.equal(storefrontLinkHandle('https://cleerpayments.com/s/bimbos-bakes'), 'bimbos-bakes');
  assert.equal(storefrontLinkHandle('cleerpayments.com/s/Bimbos-Bakes/'), 'bimbos-bakes');
  assert.equal(storefrontLinkHandle('https://app.cleerpayments.com/s/bimbos-bakes?listing=x'), 'bimbos-bakes');
  // cleer.ng is not a Cleer address.
  assert.equal(storefrontLinkHandle('https://app.cleer.ng/s/bimbos-bakes'), null);
  assert.equal(storefrontLinkHandle('https://cleer-payments.com.ng/s/bimbos-bakes'), null);
  assert.equal(storefrontLinkHandle('https://cleerpayments.com.evil.io/s/bimbos-bakes'), null);
  assert.equal(storefrontLinkHandle('https://cleerpayments.com@evil.io/s/bimbos-bakes'), null);
  assert.equal(storefrontLinkHandle('https://cleerpayments.com/pay/7KQ2M'), null);
  assert.equal(storefrontLinkHandle('0803 123 4567'), null);
  assert.deepEqual(parseSubject('https://cleerpayments.com/s/bimbos-bakes'), { type: 'HANDLE', value: 'bimbos-bakes', key: 'HANDLE:bimbos-bakes' });
  // Typed handles, phones and accounts read as before.
  assert.equal(parseSubject('@bimbos-bakes')?.key, 'HANDLE:bimbos-bakes');
  assert.equal(parseSubject('0803 123 4567')?.key, 'PHONE:+2348031234567');
  assert.equal(parseSubject('0123456789 · OPay')?.key, 'ACCOUNT:0123456789');
});

const owner = { id: 'u1', kycTier: 'BUSINESS', accountStatus: 'ACTIVE', trustScore: 88, completedCount: 40, businessName: 'Bimbo Ltd',
  legalFirstName: 'Bimbo', legalLastName: 'Ade', createdAt: '2024-01-01T00:00:00Z' };
const shop = { id: 's1', handle: 'bimbos-bakes', name: 'Bimbo’s Bakes', ownerId: 'u1', status: 'LIVE' };

test('the match card shows the live shop, its trust score and checks; never a paused shop or a restricted owner', () => {
  assert.deepEqual(sellerMatch(shop, owner), { handle: 'bimbos-bakes', name: 'Bimbo’s Bakes', trust: 88, verified: true, business: true });
  assert.equal(sellerMatch({ ...shop, status: 'PAUSED' }, owner), null);
  assert.equal(sellerMatch(shop, { ...owner, accountStatus: 'FROZEN' }), null);
  assert.equal(sellerMatch(null, owner), null);
  assert.deepEqual(sellerMatch(shop, { ...owner, kycTier: 'NIN' }), { handle: 'bimbos-bakes', name: 'Bimbo’s Bakes', trust: 88, verified: true, business: false });
});

test('checking a Cleer shop link returns the seller with the usual report check', async () => {
  const client = { models: {
    Storefront: { storefrontByHandle: async ({ handle }: { handle: string }) => ({ data: handle === 'bimbos-bakes' ? [shop] : [] }) },
    User: { get: async ({ id }: { id: string }) => ({ data: id === 'u1' ? owner : null }) },
    ScamReport: { reportsBySubject: async () => ({ data: [] }) },
  } };
  const allow = async () => true;
  const r: any = await scamCheck(client, { sub: 'buyer' }, 'https://cleerpayments.com/s/bimbos-bakes', Date.parse('2026-12-08T00:00:00Z'), allow);
  assert.equal(r.kind, 'clean');
  assert.equal(r.subject, 'HANDLE');
  assert.equal(r.seller.name, 'Bimbo’s Bakes');
  assert.equal(r.seller.trust, 88);
  const none: any = await scamCheck(client, { sub: 'buyer' }, 'https://cleerpayments.com/s/nobody-here', Date.parse('2026-12-08T00:00:00Z'), allow);
  assert.equal(none.seller, null);
  assert.equal(none.kind, 'fresh');
});
