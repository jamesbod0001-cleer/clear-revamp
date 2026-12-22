import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// Home's "Pay again": a buyer starts a new deal with a seller they paid before. The app sends only the finished deal's
// id; the server locks the new link to that seller's number, which the buyer never sees.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/client-write/handler');
const create = (input: any, sub = 'buyer') => handler({ identity: { sub }, arguments: { action: 'createAgreement', input: JSON.stringify(input) } });
const base = { initiatorRole: 'SENDER', amount: 5000, currency: 'NGN', disbursementType: 'ONE_TIME', category: 'physical_goods', description: 'Phone', expectedReleaseDate: '2030-01-01', recipientAccountNumber: 'PENDING', recipientBankCode: 'PENDING' };
const sellerPhone = '+2348030000111';

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', firstName: 'Tunde' });
  db.seed('User', { id: 'seller', firstName: 'Ada', phoneNumber: sellerPhone, isPhoneVerified: true });
  db.seed('Agreement', { id: 'old', status: 'RELEASED', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], amount: 9000, currency: 'NGN', description: 'Shoes' });
});

test('the new deal’s link is locked to the seller of the finished deal, and the reply carries no number', async () => {
  const raw = await create({ agreement: base, options: { againOf: 'old' } });
  assert.doesNotMatch(String(raw), /803/);
  const a = db.table('Agreement').get(JSON.parse(raw).id)!;
  assert.equal(a.invitedPhone, sellerPhone);
  assert.equal(a.linkLocked, true);
  assert.equal(a.senderId, 'buyer');
});

test('only the buyer of a cleanly finished deal can pay its seller again', async () => {
  await assert.rejects(create({ agreement: base, options: { againOf: 'old' } }, 'seller'), /NOT_FOUND/);
  db.seed('Agreement', { ...db.table('Agreement').get('old')!, status: 'CANCELLED' });
  await assert.rejects(create({ agreement: base, options: { againOf: 'old' } }), /NOT_FOUND/);
  await assert.rejects(create({ agreement: base, options: { againOf: 'nope' } }), /NOT_FOUND/);
  db.seed('Agreement', { ...db.table('Agreement').get('old')!, status: 'RELEASED' });
  // A seller asking for money can't use it to lock a link to someone else's number.
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '044', userId: 'buyer', accountName: 'Tunde' });
  await assert.rejects(create({ agreement: { ...base, initiatorRole: 'RECIPIENT', recipientAccountNumber: '0123456789', recipientBankCode: '044' }, options: { againOf: 'old' } }), /INVALID_AGAIN/);
  db.seed('UserBlock', { id: 'seller_buyer', blockerId: 'seller', blockedId: 'buyer' });
  await assert.rejects(create({ agreement: base, options: { againOf: 'old' } }), /BLOCKED/);
  db.table('UserBlock').clear();
  db.seed('User', { id: 'seller', firstName: 'Ada', phoneNumber: sellerPhone, isPhoneVerified: true, accountStatus: 'CLOSED' });
  await assert.rejects(create({ agreement: base, options: { againOf: 'old' } }), /AGAIN_UNAVAILABLE/);
  assert.equal(db.rows('Agreement').length, 1, 'nothing new was written');
});

test('a number the buyer typed wins over pay again', async () => {
  const out = JSON.parse(await create({ agreement: base, options: { againOf: 'old', invitedPhone: '+2348030000999' } }));
  assert.equal(db.table('Agreement').get(out.id)!.invitedPhone, '+2348030000999');
});
