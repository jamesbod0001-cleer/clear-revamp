import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { createGuestDeal, ensureGuestUser, guestUserId, isGuestId, reserveGuestSpend, startGuestCheckout } from './guest-deal';
import { newBuyers } from './bring-buyers';
import { RULES } from './rules';

// Pay without an account, step 2. High risk: limits counted atomically, only fixed prices, every link check applies.
const NG = '+2348031234567';
const ADDRESS = { address: '14 Adeniyi Jones Ave, Ikeja', state: 'Lagos', landmark: 'blue gate' };

/** Stand-in for the limits table: GetCommand, PutCommand and ADD with the "room" condition. */
const fakeStore = () => {
  const items = new Map<string, any>();
  return {
    items,
    send: async (cmd: any) => {
      const i = cmd.input, id = i.Item?.id ?? i.Key?.id, name = cmd.constructor.name;
      if (name === 'GetCommand') return { Item: items.get(id) };
      if (name !== 'TransactWriteCommand') throw new Error('Unexpected command');
      const next = new Map([...items].map(([k,v]) => [k, {...v}]));
      for (const op of i.TransactItems) {
        if (op.Put) {
          if (next.has(op.Put.Item.id)) throw new Error('ConditionalCheckFailed');
          next.set(op.Put.Item.id, {...op.Put.Item});
        } else {
          const u = op.Update, field = /ADD (\w+)/.exec(u.UpdateExpression)![1];
          const row = next.get(u.Key.id) ?? {id: u.Key.id};
          if ((row[field] ?? 0) > u.ExpressionAttributeValues[':room']) throw new Error('ConditionalCheckFailed');
          row[field] = (row[field] ?? 0) + u.ExpressionAttributeValues[':by'];
          next.set(u.Key.id, row);
        }
      }
      items.clear();
      for (const [k,v] of next) items.set(k,v);
      return {};
    },
  };
};

const seed = () => {
  const db = new FakeDb();
  db.seed('User', { id: 'tunde', firstName: 'Tunde', phoneNumber: '+2348099990000', accountStatus: 'ACTIVE', kycTier: 'NIN', trustScore: 82, completedCount: 12 });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', userId: 'tunde', createdAt: '2026-01-01T00:00:00Z' });
  db.seed('PaymentLink', { id: 'l1', ownerId: 'tunde', active: true, amount: 25_000, title: 'Wireless headphones', category: 'physical_goods' });
  db.seed('PaymentLink', { id: 'open', ownerId: 'tunde', active: true, amount: null, title: 'Any amount' });
  db.seed('PaymentLink', { id: 'big', ownerId: 'tunde', active: true, amount: 45_000, title: 'Speaker' });
  return db;
};

test('the guest record holds no phone number, and guests never count toward rewards', async () => {
  const db = new FakeDb();
  const u: any = await ensureGuestUser(db.client(), NG, 'Ngozi', '2026-12-10T10:00:00Z');
  assert.equal(u.id, guestUserId(NG));
  assert.ok(isGuestId(u.id));
  assert.ok(!JSON.stringify(u).includes('8031234567'), 'the number is not on the guest record');
  assert.equal(u.firstName, 'Ngozi');
  assert.equal(u.isPhoneVerified, false, 'no account texts go to the marker');
  const deals = [{ id: 'd', status: 'RELEASED', senderId: u.id, recipientId: 'tunde', paymentLinkId: 'l1', createdAt: '2026-12-10T10:00:00Z' }];
  assert.deepEqual(newBuyers(deals, new Map([[u.id, { createdAt: '2026-12-10T09:00:00Z' }]]), 'tunde'), []);
});

test('a guest order from a fixed-price link: accepted, address sealed, number kept on the deal for texts', async () => {
  const db = seed();
  const r = await createGuestDeal(db.client(), NG, 'Ngozi', { linkId: 'l1', delivery: 'COLLECT', address: ADDRESS, channel: 'video' }, { secret: 's', now: '2026-12-10T10:00:00Z' });
  const a: any = db.table('Agreement').get(r.id);
  assert.equal(a.senderId, guestUserId(NG));
  assert.equal(a.status, 'AWAITING_FUNDING');
  assert.equal(a.invitedPhone, NG);
  assert.equal(a.deliveryChoice, 'SELF');
  assert.ok(!String(a.deliveryDropoff).includes('Adeniyi'), 'the address is sealed');
  assert.equal(r.total, 25_775, 'the buyer pays the Cleer fee');
});

test('refused: an open amount, over the per-deal limit, the seller’s own number, a closed link or a paused pay code', async () => {
  const db = seed();
  const go = (linkId: string, phone = NG) => createGuestDeal(db.client(), phone, 'Ngozi', { linkId, delivery: 'COLLECT', address: ADDRESS }, { secret: 's' });
  await assert.rejects(go('open'), /ACCOUNT_NEEDED/);
  await assert.rejects(go('big'), /GUEST_LIMIT/);
  await assert.rejects(go('l1', '+2348099990000'), /OWN_LINK/);
  db.table('PaymentLink').get('l1')!.guardState = 'PAUSED';
  await assert.rejects(go('l1'), /PAY_CODE_NOT_OPEN/);
  db.table('PaymentLink').get('l1')!.guardState = null;
  db.table('PaymentLink').get('l1')!.active = false;
  await assert.rejects(go('l1'), /UNAVAILABLE/);
  await assert.rejects(createGuestDeal(db.client(), NG, 'N', { linkId: 'big', address: ADDRESS }, { secret: 's' }), /GUEST_LIMIT|DELIVERY_NOT_CHOSEN/);
});

test('a restricted guest stays restricted', async () => {
  const db = seed();
  db.seed('User', { id: guestUserId(NG), firstName: 'N', accountStatus: 'FROZEN' });
  await assert.rejects(createGuestDeal(db.client(), NG, 'N', { linkId: 'l1', delivery: 'COLLECT', address: ADDRESS }, { secret: 's' }), /GUEST_REFUSED/);
});

test('limits: a day and a month in all, deals a day, a deal counted once however many retries', async () => {
  const store = fakeStore(), now = Date.parse('2026-12-10T10:00:00Z');
  const o = { store, table: 't', now };
  await reserveGuestSpend(NG, 'a1', 20_000, o);
  await reserveGuestSpend(NG, 'a1', 20_000, o);  // the same deal again: not counted twice
  await assert.rejects(reserveGuestSpend(NG, 'a2', 15_000, o), /a day/, `over ₦${RULES.guestPay.perDay} a day`);
  await reserveGuestSpend(NG, 'a3', 10_000, o);
  await assert.rejects(reserveGuestSpend(NG, 'a4', 100, o), /a day/);
  // A refused deal is not counted at all.
  assert.equal([...store.items.values()].find(r => String(r.id).startsWith('GUESTCOUNT'))!.deals, 2);
  // Over the month across days.
  for (const [i, day] of ['2026-12-11', '2026-12-12', '2026-12-13'].entries()) await reserveGuestSpend(NG, `m${i}`, 30_000, { ...o, now: Date.parse(`${day}T10:00:00Z`) }).catch(e => assert.match(String(e), /a month/));
  await assert.rejects(reserveGuestSpend(NG, 'm9', 30_000, { ...o, now: Date.parse('2026-12-20T10:00:00Z') }), /a month/);
  await assert.rejects(reserveGuestSpend(NG, 'x', RULES.guestPay.perDeal + 1, o), /at a time/);
});

test('deals a day are capped', async () => {
  const store = fakeStore(), o = { store, table: 't', now: Date.parse('2026-12-10T10:00:00Z') };
  for (let i = 0; i < RULES.guestPay.dealsPerDay; i++) await reserveGuestSpend('+2348011112222', `d${i}`, 1_000, o);
  await assert.rejects(reserveGuestSpend('+2348011112222', 'd9', 1_000, o), /orders a day/);
});

test('only the guest whose number is on the deal can pay it', async () => {
  const db = seed();
  const r = await createGuestDeal(db.client(), NG, 'Ngozi', { linkId: 'l1', delivery: 'COLLECT', address: ADDRESS }, { secret: 's' });
  const before = { ...process.env };
  Object.assign(process.env, { FLW_HOSTED_CARDS_ENABLED: 'true', FLW_PAYMENTS_READY: 'true', CHECKOUT_REDIRECT_HOSTS: 'cleerpayments.com' });
  try {
    await assert.rejects(startGuestCheckout(db.client(), '+2348022223333', { agreementId: r.id, redirectUrl: 'https://cleerpayments.com/paid' }, { store: fakeStore(), table: 't' }), /NOT_FOUND|FORBIDDEN/);
    await assert.rejects(startGuestCheckout(db.client(), NG, { agreementId: r.id, redirectUrl: 'https://evil.example/paid' }, { store: fakeStore(), table: 't' }), /INVALID_REDIRECT|PAYMENT/);
  } finally { process.env = before; }
});

test('“Create my account”: a confirmed number takes its guest deals; nothing moves for an unconfirmed number or a frozen guest', async () => {
  const db = seed();
  const r = await createGuestDeal(db.client(), NG, 'Ngozi', { linkId: 'l1', delivery: 'COLLECT', address: ADDRESS }, { secret: 's' });
  db.seed('Transaction', { id: 't1', agreementId: r.id, owner: guestUserId(NG), status: 'SUCCESSFUL' });
  const { claimGuestDeals } = await import('./guest-deal');
  assert.equal(await claimGuestDeals(db.client(), 'ngozi-account', NG, false), 0, 'unconfirmed number');
  assert.equal(await claimGuestDeals(db.client(), 'someone', '+2348099998888', true), 0, 'another number');
  assert.equal(await claimGuestDeals(db.client(), 'ngozi-account', NG, true), 1);
  const a: any = db.table('Agreement').get(r.id);
  assert.equal(a.senderId, 'ngozi-account');
  assert.deepEqual(a.participants.sort(), ['ngozi-account', 'tunde']);
  assert.equal((db.table('Transaction').get('t1') as any).owner, 'ngozi-account');
  assert.equal((db.table('User').get(guestUserId(NG)) as any).accountStatus, 'CLOSED', 'the number pays through the account from now on');
  await assert.rejects(createGuestDeal(db.client(), NG, 'N', { linkId: 'l1', delivery: 'COLLECT', address: ADDRESS }, { secret: 's' }), /GUEST_REFUSED/);

  const db2 = seed();
  await createGuestDeal(db2.client(), NG, 'Ngozi', { linkId: 'l1', delivery: 'COLLECT', address: ADDRESS }, { secret: 's' });
  (db2.table('User').get(guestUserId(NG)) as any).accountStatus = 'FROZEN';
  assert.equal(await claimGuestDeals(db2.client(), 'ngozi-account', NG, true), 0, 'a frozen guest is for staff to decide');
});

test('concurrent reservation of the same deal counts exactly once', async () => {
  const store = fakeStore(), o = {store, table:'t', now: Date.parse('2026-12-10T10:00:00Z')};
  await Promise.all(Array.from({length: 8}, () => reserveGuestSpend(NG, 'same', 20000, o)));
  assert.equal([...store.items.values()].find(r => r.id.startsWith('GUESTCOUNT')).deals, 1);
  await assert.rejects(reserveGuestSpend(NG, 'same', 1000, o), /PRICE_CHANGED/);
});
test('guest retries resume the original deal even if the link closed', async () => {
  const db = seed(), p = {linkId:'l1', delivery:'COLLECT', address:ADDRESS, requestId:'a1234567-1234-1234-1234-123456789012'};
  const a = await createGuestDeal(db.client(), NG, 'Ngozi', p, {secret:'s'});
  db.table('PaymentLink').get('l1')!.active = false;
  const b = await createGuestDeal(db.client(), NG, 'Ngozi', p, {secret:'s'});
  assert.deepEqual(b,a);
  assert.equal(db.table('Agreement').size,1);
});

test('the guest’s page learns who carries the Cleer fee (buyer unless the deal splits it)', async () => {
  const db = seed();
  const r: any = await createGuestDeal(db.client(), NG, 'Ngozi', { linkId: 'l1', delivery: 'COLLECT', address: ADDRESS }, { secret: 's' });
  assert.equal(r.feeBearer, 'SENDER');
});
