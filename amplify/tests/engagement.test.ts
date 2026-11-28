import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { marshall } from '@aws-sdk/util-dynamodb';
import { FakeDb } from '../test-support/fake-backend';
import { settleWithdrawal } from '../functions/shared/referral-money';
const db = new FakeDb(), client = db.client();
(globalThis as any).__fakeClient = client;
const { handler: write } = await import('../functions/client-write/handler');
const { handler: growth } = await import('../functions/growth-action/handler');
const { handler: completeHandler } = await import('../functions/log-agreement-status/handler');
const completed = (event: any) => Promise.resolve(completeHandler(event, {} as any, () => {}));
const call = (action: string, payload: any = {}, sub = 'buyer') => Promise.resolve(growth({ identity: { sub }, arguments: { action, payload: JSON.stringify(payload) } } as any, {} as any, () => {}));
const stream = (a: any) => ({ Records: [{ eventID: 'event', dynamodb: { SequenceNumber: '1', OldImage: marshall({ ...a, status: 'PROCESSING_RELEASE' }), NewImage: marshall(a) } }] }) as any;
beforeEach(() => { db.tables.clear(); for (const id of ['buyer', 'seller', 'referrer', 'stranger']) db.seed('User', { id, firstName: id, lastName: 'Person', level: 'BRONZE' }); });
test('counterparty context projects names only to actual agreement participants', async () => {
  db.seed('Agreement', { id: 'a', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], status: 'AWAITING_FUNDING', initiatorRole: 'SENDER' });
  const args = { action: 'agreementContext', input: JSON.stringify({ ids: ['a'] }) };
  await assert.rejects(write({ identity: { sub: 'stranger' }, arguments: args }), /NOT_FOUND/);
  const result = JSON.parse(await write({ identity: { sub: 'buyer' }, arguments: args }));
  assert.equal(result.a.recipientName, 'seller Person');
  assert.equal(result.a.chatAccepted, false);
  assert.equal(result.a.phoneNumber, undefined);
});
test('activity details are owner scoped, mark that item read and link only participant agreements', async () => {
  db.seed('Activity', { id: 'activity', userId: 'buyer', heading: 'Paid', entityId: 'a', isRead: false });
  db.seed('Agreement', { id: 'a', participants: ['buyer', 'seller'] });
  await assert.rejects(call('activityDetails', { id: 'activity' }, 'stranger'), /NOT_FOUND/);
  assert.equal(db.rows('Activity')[0].isRead, false);
  assert.equal(JSON.parse(await call('activityDetails', { id: 'activity' }) as string).agreementId, 'a');
  assert.equal(db.rows('Activity')[0].isRead, true);
});
test('referral onboarding retries create a single referral and a stable share code', async () => {
  db.seed('User', { id: 'referrer', firstName: 'Referrer', referralCode: 'WELCOME' });
  await call('onboard', { referralCode: 'welcome' }); await call('onboard', { referralCode: 'welcome' });
  assert.equal(db.rows('Referral').length, 1); assert.equal(db.rows('Promo').length, 1);
  const first = JSON.parse(await call('referralSummary') as string).code;
  assert.equal(JSON.parse(await call('referralSummary') as string).code, first);
});
test('release retries credit a referral exactly once and do not permanently reject a referrer deal', async () => {
  db.seed('User', { ...db.table('User').get('buyer'), referredByCode: 'WELCOME' });
  db.seed('Referral', { id: 'r', referrerId: 'referrer', refereeId: 'buyer', code: 'WELCOME', status: 'JOINED', rewardAmount: 1000 });
  const a = { id: 'a', senderId: 'buyer', recipientId: 'referrer', amount: 10000, currency: 'NGN', status: 'RELEASED' };
  db.seed('Agreement', a); await completed(stream(a));
  assert.equal(db.rows('Referral')[0].status, 'JOINED');
  const b = { ...a, id: 'b', recipientId: 'seller' }; db.seed('Agreement', b);
  await completed(stream(b)); await completed(stream(b));
  assert.equal(db.rows('Referral')[0].status, 'PAID'); assert.equal(db.table('User').get('referrer')!.referralBalance, 1000);
});
test('reward failures after completion counters remain retryable', async () => {
  db.seed('User', { ...db.table('User').get('buyer'), referredByCode: 'WELCOME' });
  db.seed('Referral', { id: 'r', referrerId: 'referrer', refereeId: 'buyer', code: 'WELCOME', status: 'JOINED' });
  const a = { id: 'a', senderId: 'buyer', recipientId: 'seller', amount: 10000, currency: 'NGN', status: 'RELEASED' }; db.seed('Agreement', a);
  const award = client.referralMoney.award; client.referralMoney.award = async () => { throw new Error('Temporary outage'); };
  assert.equal((await completed(stream(a)) as any).batchItemFailures.length, 1);
  client.referralMoney.award = award; await completed(stream(a));
  assert.equal(db.table('User').get('referrer')!.referralBalance, 1000);
});
test('withdrawal timeout keeps a durable pending claim; a terminal failure restores once without losing later earnings', async () => {
  db.seed('User', { id: 'buyer', firstName: 'Buyer', lastName: 'Person', referralBalance: 1000 });
  db.seed('PayoutDestination', { userId: 'buyer', accountNumber: '0123456789', bankCode: '058', accountName: 'Buyer Person', bankName: 'Bank' });
  const original = globalThis.fetch; globalThis.fetch = async () => { throw new Error('Provider timeout'); };
  try { await call('withdrawReferral'); await assert.rejects(call('withdrawReferral'), /BELOW_MINIMUM/); }
  finally { globalThis.fetch = original; }
  const w = db.rows('ReferralWithdrawal')[0]; assert.equal(w.status, 'PENDING');
  db.seed('User', { ...db.table('User').get('buyer'), referralBalance: 250 });
  await settleWithdrawal(client, w, false); await settleWithdrawal(client, w, false);
  assert.equal(db.table('User').get('buyer')!.referralBalance, 1250);
});
test('sandbox customer cache is not returned as a live payment profile or vice versa', async () => {
  db.seed('User', { id: 'buyer', flutterwaveCustomerId: 'legacy-unscoped', paymentCustomerLiveId: 'live-only', paymentCustomerSandboxId: 'sandbox-only' });
  const result = JSON.parse(await write({ identity: { sub: 'buyer' }, arguments: { action: 'paymentCustomer', input: '{}' } }));
  assert.equal(result.id, 'sandbox-only');
});
test('unconfigured hosted cards are rejected before reserving volume or creating a transaction', async () => {
  await assert.rejects(write({ identity: { sub: 'buyer' }, arguments: { action: 'startHostedCheckout', input: JSON.stringify({ agreementId: 'a' }) } }), /PAYMENT_METHOD_UNAVAILABLE/);
  assert.equal(db.rows('Transaction').length, 0);
  assert.equal(db.rows('VolumeLedger').length, 0);
});
test('an invited account is told when the agreement is published, not while it is a draft', async () => {
  db.seed('User', { id: 'invitee', firstName: 'Ada', phoneNumber: '+2348030000000', isPhoneVerified: true });
  db.seed('Agreement', { id: 'draft', shortCode: 'DRFT-0000-0001', description: 'Phone', amount: 5000, currency: 'NGN', status: 'DRAFT', initiatorRole: 'SENDER', initiatorId: 'buyer', senderId: 'buyer', participants: ['buyer'], disbursementType: 'ONE_TIME', category: 'physical_goods' });
  await call('setAgreementOptions', { agreementId: 'draft', feeBearer: 'SENDER', invitedPhone: '+2348030000000' });
  const told = () => db.rows('Activity').filter((r: any) => r.userId === 'invitee');
  assert.equal(told().length, 0);
  await write({ identity: { sub: 'buyer' }, arguments: { action: 'updateAgreement', input: JSON.stringify({ id: 'draft', status: 'AWAITING_RECIPIENT' }) } });
  assert.equal(db.table('Agreement').get('draft')!.status, 'AWAITING_RECIPIENT');
  assert.equal(told().length, 1);
  assert.match(told()[0].body ?? told()[0].message ?? JSON.stringify(told()[0]), /DRFT-0000-0001/);
});

test('the rating endpoint prevents premature ratings and concurrent duplicate reviews', async () => {
  const agreement = db.seed('Agreement', { id: 'rating-deal', senderId: 'buyer', recipientId: 'seller',
    participants: ['buyer', 'seller'], status: 'PROCESSING_RELEASE' });
  const payload = { agreementId: agreement.id, stars: 5 };
  await assert.rejects(call('submitRating', payload), /NOT_ALLOWED/);
  db.seed('Agreement', { ...agreement, status: 'RELEASED', releasedAt: new Date().toISOString() });
  await assert.rejects(call('submitRating', payload, 'stranger'), /NOT_ALLOWED/);
  const results = await Promise.allSettled([call('submitRating', payload), call('submitRating', payload)]);
  assert.equal(results.filter(r => r.status === 'fulfilled').length, 1);
  assert.equal(db.rows('Rating').length, 1);
  assert.equal(JSON.parse(await call('completedDealRatingStatus', payload) as string).available, false);
});

test('ratings stay hidden until both parties submit or the seven-day window ends', async () => {
  const now = Date.now();
  const a = db.seed('Agreement', { id: 'blind-deal', senderId: 'buyer', recipientId: 'seller',
    participants: ['buyer', 'seller'], status: 'RELEASED', releasedAt: new Date(now - 60_000).toISOString() });
  const payload = { agreementId: a.id };
  const view = async (sub: string) => JSON.parse(await call('completedDealRatingStatus', payload, sub) as string);
  await call('submitRating', { ...payload, stars: 4, tags: ['AS_DESCRIBED'] }, 'buyer');
  assert.equal((await view('seller')).receivedStars, null);
  await assert.rejects(call('submitRating', { ...payload, stars: 3, comment: 'call me' }, 'seller'), /INVALID_RATING/);
  await call('submitRating', { ...payload, stars: 5, tags: ['PAID_PROMPTLY'] }, 'seller');
  assert.equal((await view('seller')).receivedStars, 4);
  assert.equal((await view('buyer')).receivedStars, 5);
  await call('submitRating', { ...payload, stars: 3, edit: true }, 'buyer');
  assert.equal((await view('seller')).receivedStars, 3);
  const mine = db.rows('Rating').find(r => r.raterId === 'buyer')!;
  db.seed('Rating', { ...mine, createdAt: new Date(now - 25 * 3_600_000).toISOString() });
  await assert.rejects(call('submitRating', { ...payload, stars: 5, edit: true }, 'buyer'), /RATING_EDIT_CLOSED/);
  db.table('Rating').delete(db.rows('Rating').find(r => r.raterId === 'seller')!.id);
  db.seed('Agreement', { ...a, releasedAt: new Date(now - 8 * 86_400_000).toISOString() });
  assert.equal((await view('seller')).receivedStars, 3);
  await assert.rejects(call('submitRating', { ...payload, stars: 5 }, 'seller'), /RATING_CLOSED/);
  assert.equal((await view('stranger')).receivedStars, undefined);
});
