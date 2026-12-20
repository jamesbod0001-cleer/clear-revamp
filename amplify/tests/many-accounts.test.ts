import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { marshall } from '@aws-sdk/util-dynamodb';
import { FakeDb } from '../test-support/fake-backend';
import { contactClaimId } from '../functions/shared/contact-claims';
import { emailSignup, type EmailSignupDeps } from '../functions/shared/email-signup';
const db = new FakeDb(), client = db.client();
(globalThis as any).__fakeClient = client;
const { handler: write } = await import('../functions/client-write/handler');
const { handler: growth } = await import('../functions/growth-action/handler');
const { handler: completeHandler } = await import('../functions/log-agreement-status/handler');

let n = 0;
const identity = () => `eu-west-1:${String(++n).padStart(8, '0')}-1111-4111-8111-111111111111`;
const sync = (sub: string, claims: Record<string, unknown>) => write({
  identity: { sub, claims: { sub, given_name: 'Ken', family_name: 'Nedy', ...claims } },
  arguments: { action: 'syncProfile', input: JSON.stringify({ identityId: identity() }) },
});
const onboard = (sub: string, code: string) => growth({ identity: { sub }, arguments: { action: 'onboard', payload: JSON.stringify({ referralCode: code }) } } as any, {} as any, () => {});
const released = (a: any) => Promise.resolve(completeHandler({ Records: [{ eventID: 'e', dynamodb: { SequenceNumber: '1',
  OldImage: marshall({ ...a, status: 'PROCESSING_RELEASE' }), NewImage: marshall(a) } }] } as any, {} as any, () => {}));
const DAY = 86_400_000;
const verified = { isPhoneVerified: true, kycTier: 'NIN', accountStatus: 'ACTIVE' };

beforeEach(() => { db.tables.clear(); });

test('a second account cannot use another spelling of a Gmail address already on an account', async () => {
  await sync('first', { phone_number: '+2348030000001', email: 'Kennedy@gmail.com', email_verified: true });
  assert.equal(db.table('User').get('first')!.email, 'kennedy@gmail.com', 'stored lowercased');
  await assert.rejects(sync('second', { phone_number: '+2348030000002', email: 'Ken.Nedy+2@gmail.com', email_verified: true }), /CONTACT_IN_USE/);
  assert.equal(db.table('User').has('second'), false);
});

test('one confirmed phone, one account', async () => {
  await sync('first', { phone_number: '+2348030000001', phone_number_verified: true });
  await assert.rejects(sync('second', { phone_number: '+2348030000001', phone_number_verified: true }), /CONTACT_IN_USE/);
  // Signing in again on the first account is unaffected.
  assert.equal(JSON.parse(await sync('first', { phone_number: '+2348030000001', phone_number_verified: true })).id, 'first');
});

test('a contact from a closed account may open a new one, marked so it gets no sign-up referral', async () => {
  await sync('old', { phone_number: '+2348030000001', phone_number_verified: true });
  db.seed('User', { ...db.table('User').get('old'), accountStatus: 'CLOSED' });
  const profile = JSON.parse(await sync('new', { phone_number: '+2348030000001', phone_number_verified: true }));
  assert.equal(profile.returningContact, true);
  assert.equal(db.table('IdentityClaim').get(contactClaimId('PHONE', '+2348030000001')!)!.userId, 'new');
});

test('a phone confirmed later that another account holds stays unconfirmed on this profile', async () => {
  await sync('owner', { phone_number: '+2348030000001', phone_number_verified: true });
  await sync('emailOnly', { phone_number: '+2348030000009', email: 'ada@example.com', email_verified: true });
  db.seed('User', { ...db.table('User').get('emailOnly'), phoneNumber: '+2348030000001' });
  const profile = JSON.parse(await sync('emailOnly', { phone_number: '+2348030000001', phone_number_verified: true, email: 'ada@example.com', email_verified: true }));
  assert.notEqual(profile.isPhoneVerified, true);
});

test('email sign-up refuses a taken address in any spelling and throwaway inboxes, before sending a code', async () => {
  let sent = 0;
  const deps = { now: () => 1, get: async () => undefined, create: async () => {}, reserve: async () => {}, seal: async () => 'c',
    provision: async () => 'token', sendCode: async () => { sent++; }, save: async (r: any, p: any) => ({ ...r, ...p }), open: async () => ({}),
    contactTaken: async (email: string) => email.replace(/\./g, '').startsWith('kennedy') } as unknown as EmailSignupDeps;
  const handle = 'a'.repeat(64);
  await assert.rejects(emailSignup(deps, 'start', { handle, email: 'ken.nedy+3@gmail.com', phone: '+2348030000001' }, '1.1.1.1'), /SIGNUP_CONTACT_REGISTERED/);
  await assert.rejects(emailSignup(deps, 'start', { handle, email: 'me@mailinator.com', phone: '+2348030000001' }, '1.1.1.1'), /SIGNUP_EMAIL_THROWAWAY/);
  assert.equal(sent, 0);
});

const referral = () => {
  db.seed('User', { id: 'referrer', firstName: 'R', referralCode: 'WELCOME', createdAt: new Date(Date.now() - 90 * DAY).toISOString(), ...verified });
  db.seed('User', { id: 'seller', firstName: 'S', ...verified });
  db.seed('Referral', { id: 'r', referrerId: 'referrer', refereeId: 'friend', code: 'WELCOME', status: 'JOINED', rewardAmount: 1000 });
};

test('an unverified friend earns nothing; after verifying, a later deal pays both once', async () => {
  referral();
  db.seed('User', { id: 'friend', firstName: 'F', referredByCode: 'WELCOME', isPhoneVerified: true, kycTier: 'PHONE' });
  const a = { id: 'a', senderId: 'friend', recipientId: 'seller', amount: 10_000, currency: 'NGN', status: 'RELEASED' };
  db.seed('Agreement', a); await released(a);
  assert.equal(db.rows('Referral')[0].status, 'JOINED');
  assert.equal(db.table('User').get('referrer')!.referralBalance ?? 0, 0);
  assert.equal(db.table('User').get('friend')!.referralBalance ?? 0, 0);
  db.seed('User', { ...db.table('User').get('friend'), kycTier: 'NIN' });
  const b = { ...a, id: 'b' }; db.seed('Agreement', b); await released(b);
  assert.equal(db.rows('Referral')[0].status, 'PAID');
  assert.equal(db.table('User').get('referrer')!.referralBalance, 1000);
  assert.equal(db.table('User').get('friend')!.referralBalance, 500);
});

test('a referral pays only when the friend trades with a separate, verified person', async () => {
  // Gamer invites their own account, then "trades" with a third account they also made.
  referral();
  db.seed('User', { id: 'friend', firstName: 'F', referredByCode: 'WELCOME', ...verified });
  db.seed('User', { id: 'seller', firstName: 'S', isPhoneVerified: true, kycTier: 'PHONE' });
  const a = { id: 'a', senderId: 'friend', recipientId: 'seller', amount: 10_000, currency: 'NGN', status: 'RELEASED' };
  db.seed('Agreement', a); await released(a);
  assert.equal(db.rows('Referral')[0].status, 'JOINED', 'the other person is not ID-verified');
  // The other person joined on the same invite code: a ring of one gamer's accounts.
  db.seed('User', { id: 'seller', firstName: 'S', referredByCode: 'WELCOME', ...verified });
  const b = { ...a, id: 'b' }; db.seed('Agreement', b); await released(b);
  assert.equal(db.rows('Referral')[0].status, 'JOINED', 'same invite code');
  // The other person is on the friend's phone install.
  db.seed('User', { id: 'seller', firstName: 'S', deviceInstallationHash: 'phone-1', ...verified });
  db.seed('User', { ...db.table('User').get('friend'), deviceInstallationHash: 'phone-1' });
  const c = { ...a, id: 'c' }; db.seed('Agreement', c); await released(c);
  assert.equal(db.rows('Referral')[0].status, 'JOINED', 'same phone');
  assert.equal(db.table('User').get('referrer')!.referralBalance ?? 0, 0);
  assert.equal(db.table('User').get('friend')!.referralBalance ?? 0, 0);
  // A real, separate, verified person: both are paid once.
  db.seed('User', { id: 'shop', firstName: 'Real', ...verified });
  const d = { ...a, id: 'd', recipientId: 'shop' }; db.seed('Agreement', d); await released(d);
  assert.equal(db.table('User').get('referrer')!.referralBalance, 1000);
  assert.equal(db.table('User').get('friend')!.referralBalance, 500);
});

// A store that counts like the shared DynamoDB counter table, so the perk limits run as they do in AWS.
function limitStore() {
  const rows = new Map<string, any>();
  const fail = () => Object.assign(new Error('conditional'), { name: 'ConditionalCheckFailedException' });
  return { rows, send: async (cmd: any) => {
    const i = cmd.input, id = i.Key?.id, row = rows.get(id);
    if (cmd.constructor.name === 'GetCommand') return { Item: row };
    const v = i.ExpressionAttributeValues;
    if (String(id).startsWith('RATE#')) {
      if (row && !(row.calls < v[':limit'])) throw fail();
      rows.set(id, { ...row, calls: (row?.calls ?? 0) + v[':one'] }); return {};
    }
    if (i.ConditionExpression === 'attribute_not_exists(kobo)' ? row?.kobo !== undefined : row?.kobo !== v[':used']) throw fail();
    rows.set(id, { ...row, kobo: v[':next'] }); return {};
  } };
}

test('Silver and Gold earn fee cashback, but only for a verified person, never on the same phone, and within ₦5,000 a month', async () => {
  (globalThis as any).__rewardLimitStore = limitStore();
  try {
    db.seed('User', { id: 'gold', firstName: 'G', level: 'GOLD', completedCount: 60, ...verified });
    db.seed('User', { id: 'silver', firstName: 'S', level: 'SILVER', isPhoneVerified: true, kycTier: 'PHONE' });
    // Seller pays the Cleer fee on ₦50,000 (2.5% + ₦150 = ₦1,400): Gold gets 25% = ₦350. The unverified Silver buyer pays nothing back.
    const a = { id: 'cb1', senderId: 'silver', recipientId: 'gold', amount: 50_000, currency: 'NGN', feeBearer: 'RECIPIENT', status: 'RELEASED' };
    db.seed('Agreement', a); await released(a);
    assert.equal(db.table('User').get('gold')!.referralBalance, 350);
    // Huge deals with other partners: the fee is capped at ₦5,000, so each earns ₦1,250, and cashback stops at the 30-day allowance.
    for (const n of [1, 2, 3, 4]) {
      db.seed('User', { id: `big${n}`, firstName: 'B', ...verified });
      const b = { id: `cb2-${n}`, senderId: `big${n}`, recipientId: 'gold', amount: 5_000_000, currency: 'NGN', feeBearer: 'RECIPIENT', status: 'RELEASED' };
      db.seed('Agreement', b); await released(b);
    }
    assert.equal(db.table('User').get('gold')!.referralBalance, 5000);
    // Trading with someone on the same phone install earns nothing.
    db.seed('User', { id: 'twin', firstName: 'T', level: 'GOLD', completedCount: 60, deviceInstallationHash: 'p', ...verified });
    db.seed('User', { id: 'twin2', firstName: 'T2', deviceInstallationHash: 'p', ...verified });
    const c = { id: 'cb3', senderId: 'twin2', recipientId: 'twin', amount: 50_000, currency: 'NGN', feeBearer: 'RECIPIENT', status: 'RELEASED' };
    db.seed('Agreement', c); await released(c);
    assert.equal(db.table('User').get('twin')!.referralBalance ?? 0, 0);
    assert.equal(db.table('User').get('silver')!.referralBalance ?? 0, 0);
  } finally { delete (globalThis as any).__rewardLimitStore; }
});

test('only the first 3 deals a year with the same person count toward a level and cashback', async () => {
  (globalThis as any).__rewardLimitStore = limitStore();
  try {
    db.seed('User', { id: 'pump', firstName: 'P', level: 'GOLD', completedCount: 60, ...verified });
    db.seed('User', { id: 'mate', firstName: 'M', ...verified });
    for (let i = 1; i <= 5; i++) {
      const a = { id: `pp${i}`, senderId: i % 2 ? 'mate' : 'pump', recipientId: i % 2 ? 'pump' : 'mate', amount: 50_000, currency: 'NGN', feeBearer: 'RECIPIENT', status: 'RELEASED' };
      db.seed('Agreement', a); await released(a);
    }
    assert.equal(db.table('User').get('pump')!.completedCount, 63);
    assert.equal(db.table('User').get('mate')!.completedCount, 3);
    // Cashback only on the 2 counted deals where Gold "pump" was the seller paying the fee (deals 1 and 3).
    assert.equal(db.rows('CashbackCredit').filter(r => r.userId === 'pump').length, 2);
    // A new partner still counts.
    db.seed('User', { id: 'other', firstName: 'O', ...verified });
    const n = { id: 'pn', senderId: 'other', recipientId: 'pump', amount: 50_000, currency: 'NGN', status: 'RELEASED' };
    db.seed('Agreement', n); await released(n);
    assert.equal(db.table('User').get('pump')!.completedCount, 64);
  } finally { delete (globalThis as any).__rewardLimitStore; }
});

test('two accounts on one phone install do not earn a referral', async () => {
  referral();
  db.seed('User', { ...db.table('User').get('referrer'), deviceInstallationHash: 'same' });
  db.seed('User', { id: 'friend', firstName: 'F', referredByCode: 'WELCOME', deviceInstallationHash: 'same', ...verified });
  const a = { id: 'a', senderId: 'friend', recipientId: 'seller', amount: 10_000, currency: 'NGN', status: 'RELEASED' };
  db.seed('Agreement', a); await released(a);
  assert.equal(db.rows('Referral')[0].status, 'JOINED');
});

test('the delivery fee does not count toward the ₦10,000 a referral needs', async () => {
  referral();
  db.seed('User', { id: 'friend', firstName: 'F', referredByCode: 'WELCOME', ...verified });
  const a = { id: 'a', senderId: 'friend', recipientId: 'seller', amount: 10_500, deliveryFee: 1_500, currency: 'NGN', status: 'RELEASED' };
  db.seed('Agreement', a); await released(a);
  assert.equal(db.rows('Referral')[0].status, 'JOINED');
});

test('a referral code attaches only to a new account that has not traded yet', async () => {
  db.seed('User', { id: 'referrer', firstName: 'R', referralCode: 'WELCOME', ...verified });
  db.seed('User', { id: 'old', firstName: 'O', createdAt: new Date(Date.now() - 8 * DAY).toISOString() });
  db.seed('User', { id: 'trader', firstName: 'T', createdAt: new Date().toISOString(), completedCount: 1 });
  db.seed('User', { id: 'new', firstName: 'N', createdAt: new Date().toISOString() });
  for (const sub of ['old', 'trader', 'new']) await onboard(sub, 'welcome');
  assert.deepEqual(db.rows('Referral').map(r => r.refereeId), ['new']);
});

test('a deal under ₦2,000 does not count toward a level', async () => {
  db.seed('User', { id: 'a1', firstName: 'A', completedCount: 0 });
  db.seed('User', { id: 'a2', firstName: 'B', completedCount: 0 });
  const small = { id: 'small', senderId: 'a1', recipientId: 'a2', amount: 1_500, currency: 'NGN', status: 'RELEASED' };
  db.seed('Agreement', small); await released(small);
  assert.equal(db.table('User').get('a1')!.completedCount, 0);
  const real = { ...small, id: 'real', amount: 5_000 }; db.seed('Agreement', real); await released(real);
  assert.equal(db.table('User').get('a1')!.completedCount, 1);
});

test('rewards cannot be withdrawn without a verified ID, or to an account the bank names differently', async () => {
  const call = () => Promise.resolve(growth({ identity: { sub: 'me' }, arguments: { action: 'withdrawReferral', payload: '{}' } } as any, {} as any, () => {}));
  db.seed('User', { id: 'me', firstName: 'Ada', lastName: 'Obi', referralBalance: 1500, isPhoneVerified: true, kycTier: 'PHONE' });
  await assert.rejects(call(), /REWARD_VERIFY_FIRST/);
  db.seed('User', { ...db.table('User').get('me'), ...verified, legalFirstName: 'Ada', legalLastName: 'Obi' });
  db.seed('PayoutDestination', { userId: 'me', accountNumber: '0123456789', bankCode: '044', accountName: 'Ada Obi', bankName: 'Access', currency: 'NGN' });
  const original = globalThis.fetch;
  globalThis.fetch = (async (url: string) => new Response(JSON.stringify(String(url).includes('/token') ? { access_token: 't' } : { data: { account_name: 'TUNDE BAKARE' } }))) as typeof fetch;
  try { await assert.rejects(call(), /NO_PAYOUT_ACCOUNT/); } finally { globalThis.fetch = original; }
  assert.equal(db.table('User').get('me')!.referralBalance, 1500);
  assert.equal(db.rows('ReferralWithdrawal').length, 0);
});
