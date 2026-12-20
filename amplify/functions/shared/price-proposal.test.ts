import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { answerPriceProposal, proposePrice } from './price-proposal';

// A seller invited to a buyer's offer proposes a different price; the buyer agrees or keeps theirs.

const CODE = 'ABCD-EFGH-JKLM';
const setup = (extra: any = {}) => {
  const db = new FakeDb();
  db.seed('User', { id: 'buyer', firstName: 'Tunde', kycTier: 'BUSINESS', accountStatus: 'ACTIVE', lifetimeVolume: 0, reservedVolume: 0 });
  db.seed('User', { id: 'shop', firstName: 'Kemi', kycTier: 'BUSINESS', accountStatus: 'ACTIVE', phoneNumber: '+2348021234567', isPhoneVerified: true, lifetimeVolume: 0, reservedVolume: 0 });
  db.seed('User', { id: 'stranger', firstName: 'Ola', kycTier: 'BUSINESS', accountStatus: 'ACTIVE', phoneNumber: '+2348099999999', isPhoneVerified: true, lifetimeVolume: 0, reservedVolume: 0 });
  db.seed('Agreement', { id: 'deal', shortCode: CODE, amount: 450000, currency: 'NGN', description: 'iPhone 13', status: 'AWAITING_RECIPIENT',
    initiatorId: 'buyer', initiatorRole: 'SENDER', senderId: 'buyer', participants: ['buyer'], disbursementType: 'ONE_TIME',
    linkLocked: true, invitedPhone: '+2348021234567', ...extra });
  const fake: any = db.client();
  // listAgreementByShortCode
  return { db, client: fake };
};
const deal = (db: FakeDb) => db.table('Agreement').get('deal')!;
const notes = (db: FakeDb, user: string) => db.rows('Activity').filter((r: any) => r.userId === user);

test('the invited shop proposes a price; the buyer is told and nothing is paid', async () => {
  const { db, client } = setup();
  await proposePrice(client, 'shop', { shortCode: CODE, amount: 480000, note: 'New stock, call 0803 123 4567' });
  const a = deal(db);
  assert.equal(a.proposedAmount, 480000);
  assert.equal(a.proposedById, 'shop');
  assert.equal(a.amount, 450000, 'the price only changes when the buyer agrees');
  assert.equal(a.proposalNote, 'New stock, call', 'a phone number in the note is removed');
  assert.match(notes(db, 'buyer')[0].heading, /Kemi proposed ₦480,000/);
});

test('a forwarded link cannot propose: only the invited number', async () => {
  const { client } = setup();
  await assert.rejects(proposePrice(client, 'stranger', { shortCode: CODE, amount: 480000 }), /LINK_LOCKED_TO_OTHER_NUMBER/);
  await assert.rejects(proposePrice(client, 'buyer', { shortCode: CODE, amount: 480000 }), /CANNOT_PROPOSE_OWN/);
});

test('too low, the same price, or a fixed-price deal is refused', async () => {
  await assert.rejects(proposePrice(setup().client, 'shop', { shortCode: CODE, amount: 1000 }), /INVALID_AMOUNT/);
  await assert.rejects(proposePrice(setup().client, 'shop', { shortCode: CODE, amount: 450000 }), /SAME_PRICE/);
  await assert.rejects(proposePrice(setup({ storefrontListingId: 'l1' }).client, 'shop', { shortCode: CODE, amount: 480000 }), /PRICE_FIXED/);
  await assert.rejects(proposePrice(setup({ deliveryFee: 3000, deliveryFeeState: 'QUOTED' }).client, 'shop', { shortCode: CODE, amount: 480000 }), /PRICE_FIXED/);
  await assert.rejects(proposePrice(setup({ acceptedAt: '2026-12-05T00:00:00.000Z', recipientId: 'shop' }).client, 'shop', { shortCode: CODE, amount: 480000 }), /PRICE_FIXED/);
});

test('a price above either side’s account limit is refused before the buyer is asked', async () => {
  const { db, client } = setup();
  db.seed('User', { ...db.table('User').get('buyer'), kycTier: 'PHONE' });
  await assert.rejects(proposePrice(client, 'shop', { shortCode: CODE, amount: 480000 }), /LIMIT_EXCEEDED/);
});

test('the buyer agrees: the price changes, the proposal clears, and the shop is told to accept', async () => {
  const { db, client } = setup();
  await proposePrice(client, 'shop', { shortCode: CODE, amount: 480000 });
  await answerPriceProposal(client, 'buyer', { agreementId: 'deal', agree: true });
  const a = deal(db);
  assert.equal(a.amount, 480000);
  assert.equal(a.proposedAmount, null);
  assert.ok(a.priceAgreedAt);
  assert.equal(a.status, 'AWAITING_RECIPIENT', 'the shop still accepts as usual');
  const told = notes(db, 'shop')[0];
  assert.match(told.heading, /Tunde agreed to ₦480,000/);
  assert.equal(told.entityId, `link:${CODE}`, 'the notice opens the link the shop was sent');
});

test('the buyer keeps their price: nothing changes but the proposal clears', async () => {
  const { db, client } = setup();
  await proposePrice(client, 'shop', { shortCode: CODE, amount: 480000 });
  await answerPriceProposal(client, 'buyer', { agreementId: 'deal', agree: false });
  assert.equal(deal(db).amount, 450000);
  assert.equal(deal(db).proposedAmount, null);
  assert.match(notes(db, 'shop')[0].heading, /Tunde kept ₦450,000/);
});

test('only the buyer answers, and only a proposal that exists', async () => {
  const { client } = setup();
  await assert.rejects(answerPriceProposal(client, 'buyer', { agreementId: 'deal', agree: true }), /NO_PROPOSAL/);
  await proposePrice(client, 'shop', { shortCode: CODE, amount: 480000 });
  await assert.rejects(answerPriceProposal(client, 'shop', { agreementId: 'deal', agree: true }), /NOT_FOUND/);
});
