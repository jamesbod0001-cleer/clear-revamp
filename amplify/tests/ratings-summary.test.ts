import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { marshall } from '@aws-sdk/util-dynamodb';
import { FakeDb } from '../test-support/fake-backend';

// Uber-style ratings: both sides rate after a completed deal; others see the average once there are enough ratings,
// and it moves the Trust Score. Gaming guards: one rating per rater, only revealed ratings count.
const db = new FakeDb(), client = db.client();
(globalThis as any).__fakeClient = client;
const { handler: growth } = await import('../functions/growth-action/handler');
const { handler: completeHandler } = await import('../functions/log-agreement-status/handler');
const { ratingSummary, ratingTrustPoints, shownRating } = await import('../functions/shared/rating-summary');
const { computeTrust } = await import('../functions/shared/trust');
const { publicSeller } = await import('../functions/shared/public-seller');

const call = (action: string, payload: any = {}, sub = 'buyer') => Promise.resolve(growth({ identity: { sub }, arguments: { action, payload: JSON.stringify(payload) } } as any, {} as any, () => {}));
const DAY = 86_400_000, ago = (ms: number) => new Date(Date.now() - ms).toISOString();
const verified = { isPhoneVerified: true, kycTier: 'NIN', accountStatus: 'ACTIVE' };
const deal = (id: string, buyer: string, seller: string, extra: any = {}) => db.seed('Agreement', { id, senderId: buyer, recipientId: seller,
  participants: [buyer, seller], status: 'RELEASED', releasedAt: ago(60_000), amount: 20_000, currency: 'NGN', ...extra });
const rating = (agreementId: string, raterId: string, rateeId: string, stars: number, createdAt = ago(8 * DAY)) =>
  db.seed('Rating', { id: `r-${agreementId}-${raterId}`, agreementId, raterId, rateeId, stars, createdAt });

beforeEach(() => { db.tables.clear(); for (const id of ['seller', 'b1', 'b2', 'b3', 'buyer', 'mate']) db.seed('User', { id, firstName: id, ...verified }); });

test('the average counts one rating per person and only ratings already revealed', async () => {
  rating('d1', 'b1', 'seller', 5); rating('d2', 'b2', 'seller', 4);
  // A friend rates five times: only their latest counts.
  for (let i = 0; i < 5; i++) rating(`m${i}`, 'mate', 'seller', 5, ago((20 - i) * DAY));
  rating('m9', 'mate', 'seller', 2, ago(9 * DAY));
  // A fresh rating the seller has not answered yet stays hidden; once the seller rates back it counts.
  rating('d3', 'b3', 'seller', 1, ago(DAY));
  assert.deepEqual(await ratingSummary(client, 'seller'), { avg: 3.7, count: 3 });
  rating('d3', 'seller', 'b3', 4, ago(DAY / 2));
  assert.deepEqual(await ratingSummary(client, 'seller'), { avg: 3, count: 4 });
});

test('others see a rating only from 3 ratings on, and it moves the Trust Score', () => {
  assert.deepEqual(shownRating({ ratingAvg: 5, ratingCount: 2 }), { rating: null, ratings: 2 });
  assert.deepEqual(shownRating({ ratingAvg: 4.8, ratingCount: 3 }), { rating: 4.8, ratings: 3 });
  assert.equal(ratingTrustPoints({ ratingAvg: 5, ratingCount: 10 }), 5);
  assert.equal(ratingTrustPoints({ ratingAvg: 4, ratingCount: 10 }), 0);
  assert.equal(ratingTrustPoints({ ratingAvg: 1, ratingCount: 10 }), -15);
  assert.equal(ratingTrustPoints({ ratingAvg: 1, ratingCount: 2 }), 0);
  const base = { completedCount: 5, ...verified };
  assert.equal(computeTrust({ ...base, ratingAvg: 2, ratingCount: 6 }), computeTrust(base) - 10);
  assert.equal(publicSeller({ ...verified, firstName: 'Ada', completedCount: 9, trustScore: 80, ratingAvg: 4.6, ratingCount: 12 })!.rating, 4.6);
});

test('rating a deal updates both people: the rated person, and the rater whose own rating is now revealed', async () => {
  rating('old1', 'b1', 'seller', 5); rating('old2', 'b2', 'seller', 5);
  deal('x', 'buyer', 'seller');
  // The buyer rated the seller earlier; it is hidden until the seller rates back.
  rating('x', 'buyer', 'seller', 2, ago(60_000));
  await call('submitRating', { agreementId: 'x', stars: 5 }, 'seller');
  const s = db.table('User').get('seller')!, b = db.table('User').get('buyer')!;
  assert.equal(s.ratingCount, 3); assert.equal(s.ratingAvg, 4);
  assert.equal(b.ratingCount, 1); assert.equal(b.ratingAvg, 5);
});

test('the other person on a deal can see your rating, a stranger cannot ask', async () => {
  db.seed('User', { ...db.table('User').get('seller'), ratingAvg: 4.7, ratingCount: 31 });
  deal('y', 'buyer', 'seller', { status: 'AWAITING_RECIPIENT' });
  const seen = JSON.parse(await call('counterpartyRecord', { agreementId: 'y' }, 'buyer') as string);
  assert.equal(seen.rating, 4.7); assert.equal(seen.ratings, 31);
  await assert.rejects(call('counterpartyRecord', { agreementId: 'y' }, 'mate'), /NOT_FOUND/);
});

test('when a deal completes, both people are asked once to rate each other', async () => {
  const a = { id: 'z', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], amount: 5000, currency: 'NGN', status: 'RELEASED', releasedAt: new Date().toISOString() };
  db.seed('Agreement', a);
  const event = { Records: [{ eventID: 'e', dynamodb: { SequenceNumber: '1', OldImage: marshall({ ...a, status: 'PROCESSING_RELEASE' }), NewImage: marshall(a) } }] };
  await completeHandler(event as any, {} as any, () => {});
  await completeHandler(event as any, {} as any, () => {});
  const asks = db.rows('Activity').filter((r: any) => /How was trading with/.test(r.heading));
  assert.deepEqual(asks.map((r: any) => r.userId).sort(), ['buyer', 'seller']);
  assert.match(asks.find((r: any) => r.userId === 'buyer')!.heading, /seller/);
});

test('the public shop level applies every condition, not just the number of deals', () => {
  const base = { accountStatus: 'ACTIVE', isPhoneVerified: true, firstName: 'Ada' };
  assert.equal(publicSeller({ ...base, kycTier: 'NIN', completedCount: 30, lostDisputes: 1 })!.sellerLevel, 'BRONZE');
  assert.equal(publicSeller({ ...base, kycTier: 'NIN', completedCount: 30, lostDisputes: 0 })!.sellerLevel, 'SILVER');
  assert.equal(publicSeller({ ...base, kycTier: 'PHONE', completedCount: 60, lostDisputes: 0 })!.sellerLevel, 'SILVER');
  assert.equal(publicSeller({ ...base, kycTier: 'NIN', completedCount: 250, lostDisputes: 0 })!.sellerLevel, 'GOLD');
  assert.equal(publicSeller({ ...base, kycTier: 'BUSINESS', completedCount: 250 })!.sellerLevel, 'PLATINUM');
  assert.equal(publicSeller({ ...base, kycTier: 'NIN', completedCount: 0 })!.sellerLevel, null);
  assert.equal(publicSeller({ ...base, kycTier: 'BUSINESS', completedCount: 250, accountStatus: 'FROZEN' })!.sellerLevel, null);
});
