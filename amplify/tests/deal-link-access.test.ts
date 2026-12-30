import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// Who may see and act on a shared deal link (owner decision, 30 Dec 2026).
//  - A deal someone has already accepted shows anyone not on it only "already accepted": no details, no Accept or
//    Decline. The people on the deal see it as before.
//  - A deal paying into a bank account the buyer named shows its details only to the owner of that account (saved on
//    Cleer in their own name) and to the buyer who made it. Anyone else signed in is told it isn't for them, with the
//    bank and last four digits only; someone signed out is asked to sign in first.
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler: previewHandler } = await import('../functions/preview-agreement/handler');
const { handler: joinHandler } = await import('../functions/join-agreement/handler');
const { cancelAction, acceptBuyerInvitation } = await import('../functions/shared/cancel');

const code = 'C2SF-2LCN-2BJ4';
const preview = (sub?: string, extra: Record<string, unknown> = {}): Promise<any> =>
  Promise.resolve(previewHandler({ arguments: { shortCode: code, ...extra }, ...(sub ? { identity: { sub } } : {}) } as any, {} as any, () => {}));
const join = (sub: string): Promise<any> => Promise.resolve(joinHandler({ arguments: { shortCode: code }, identity: { sub } } as any, {} as any, () => {}));
/** Nothing about the deal in a refusal: not the amount, the item, the buyer's name or the account holder's. */
const revealsNothing = async (p: Promise<unknown>, code: RegExp) => {
  const e: any = await p.then(() => assert.fail('expected a refusal'), (e) => e);
  assert.match(String(e?.message), code);
  assert.doesNotMatch(String(e?.message), /5,?000|massage|Peace|Okafor|ADA|0123456789/i);
  return String(e.message);
};

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', firstName: 'Peace', lastName: 'Okafor', phoneNumber: '+2348030000009' });
  db.seed('User', { id: 'seller', firstName: 'Ada', lastName: 'Eze', phoneNumber: '+2348030000001', kycTier: 'PHONE', lifetimeVolume: 0 });
  db.seed('User', { id: 'stranger', firstName: 'Sam', lastName: 'Bello', phoneNumber: '+2348030000002', kycTier: 'PHONE', lifetimeVolume: 0 });
});

// ---- Already accepted ----------------------------------------------------------------------------------------------

const acceptedOffer = (extra: Record<string, unknown> = {}) => db.seed('Agreement', {
  id: 'a', shortCode: code, initiatorId: 'buyer', senderId: 'buyer', recipientId: 'seller', initiatorRole: 'SENDER',
  status: 'AWAITING_FUNDING', acceptedAt: '2026-12-29T10:00:00.000Z', amount: 5000, currency: 'NGN', description: 'massage',
  category: 'SERVICES', disbursementType: 'ONE_TIME', participants: ['buyer', 'seller'],
  recipientAccountNumber: '0123456789', recipientBankCode: '058', ...extra,
});

test('an accepted deal shows someone signed out only that it was accepted', async () => {
  acceptedOffer();
  const msg = await revealsNothing(preview(), /^LINK_ALREADY_USED\|/);
  assert.match(msg, /already been accepted/);
});

test('an accepted deal shows a signed-in stranger only that it was accepted', async () => {
  acceptedOffer();
  await revealsNothing(preview('stranger'), /^LINK_ALREADY_USED\|.*already been accepted/);
  // Accepted but the seller is still choosing delivery: the deal is still AWAITING_RECIPIENT.
  db.tables.get('Agreement')!.clear();
  acceptedOffer({ status: 'AWAITING_RECIPIENT' });
  await revealsNothing(preview('stranger'), /^LINK_ALREADY_USED\|/);
  // Paid, under way, finished: accepted, not "gone".
  for (const status of ['FUNDED', 'IN_PROGRESS', 'RELEASED']) {
    db.tables.get('Agreement')!.clear();
    acceptedOffer({ status });
    await revealsNothing(preview('stranger'), /^LINK_ALREADY_USED\|/);
    await revealsNothing(preview(), /^LINK_ALREADY_USED\|/);
  }
});

test('a seller’s request a buyer has joined is accepted too', async () => {
  db.seed('Agreement', { id: 'r', shortCode: code, initiatorId: 'seller', recipientId: 'seller', senderId: 'buyer', initiatorRole: 'RECIPIENT',
    status: 'AWAITING_FUNDING', amount: 5000, currency: 'NGN', description: 'massage', category: 'SERVICES', disbursementType: 'ONE_TIME',
    participants: ['seller', 'buyer'] });
  await revealsNothing(preview('stranger'), /^LINK_ALREADY_USED\|/);
  await revealsNothing(preview(), /^LINK_ALREADY_USED\|/);
  assert.equal((await preview('buyer')).amount, 5000);
});

test('the people on an accepted deal still see it in full', async () => {
  acceptedOffer();
  for (const sub of ['buyer', 'seller']) {
    const p = await preview(sub);
    assert.equal(p.amount, 5000, sub);
    assert.equal(p.description, 'massage', sub);
    assert.equal(p.isInvitee, true, sub);
  }
});

test('a cancelled deal is still "no longer available", and an open ordinary link still opens for anyone', async () => {
  acceptedOffer({ status: 'CANCELLED' });
  await assert.rejects(preview('stranger'), /no longer available/);
  db.tables.get('Agreement')!.clear();
  acceptedOffer({ status: 'AWAITING_RECIPIENT', acceptedAt: null, recipientId: null, participants: ['buyer'] });
  assert.equal((await preview('stranger')).amount, 5000);
  assert.equal((await preview()).amount, 5000, 'an ordinary open link shows a signed-out visitor the deal, as before');
});

// ---- Pay to a bank account -----------------------------------------------------------------------------------------

const bankDeal = (extra: Record<string, unknown> = {}) => db.seed('Agreement', {
  id: 'b', shortCode: code, initiatorId: 'buyer', senderId: 'buyer', initiatorRole: 'SENDER', status: 'AWAITING_RECIPIENT',
  amount: 5000, currency: 'NGN', description: 'massage', category: 'SERVICES', disbursementType: 'ONE_TIME', participants: ['buyer'],
  payoutLocked: true, expectedRecipientName: 'ADA EZE', recipientAccountNumber: '0123459765', recipientBankCode: '999992', ...extra,
});
const ownersAccount = (userId = 'seller') => db.seed('PayoutDestination', {
  accountNumber: '0123459765', bankCode: '999992', currency: 'NGN', bankName: 'OPay', accountName: 'Ada Eze', userId,
});

test('a bank-account deal opened signed out: sign in first, nothing about the deal', async () => {
  bankDeal();
  ownersAccount();
  const msg = await revealsNothing(preview(), /^SIGN_IN_TO_CHECK\|/);
  assert.match(msg, /Sign in/);
  assert.doesNotMatch(msg, /OPay|9765/, 'not even the account, until someone signs in');
  // A texted code does not get round it either.
  await revealsNothing(preview(undefined, { unlockCode: '123456' }), /^SIGN_IN_TO_CHECK\|/);
});

test('a bank-account deal opened by someone signed in who has not got that account: not for you, bank and last four only', async () => {
  bankDeal();
  // Nobody has saved the account yet.
  let msg = await revealsNothing(preview('stranger'), /^DEAL_NOT_FOR_YOU\|/);
  assert.match(msg, /OPay ••••9765/);
  assert.match(msg, /add it as a payout bank in your own name/i);
  // The owner has saved it: still not the stranger's.
  ownersAccount();
  msg = await revealsNothing(preview('stranger'), /^DEAL_NOT_FOR_YOU\|/);
  assert.match(msg, /OPay ••••9765/);
});

test('a bank-account deal opens in full for the account’s owner and for the buyer who made it', async () => {
  bankDeal();
  ownersAccount();
  const owner = await preview('seller');
  assert.equal(owner.amount, 5000);
  assert.equal(owner.description, 'massage');
  assert.equal(owner.isInvitee, true);
  assert.equal(owner.recipientAccountNumber, '••••9765');
  const creator = await preview('buyer');
  assert.equal(creator.amount, 5000);
  assert.equal(creator.recipientAccountName, 'Ada Eze');
});

test('an accepted bank-account deal: "already accepted" for anyone not on it, in full for the two on it', async () => {
  bankDeal({ status: 'AWAITING_FUNDING', acceptedAt: '2026-12-29T10:00:00.000Z', recipientId: 'seller', participants: ['buyer', 'seller'] });
  ownersAccount();
  await revealsNothing(preview(), /^LINK_ALREADY_USED\|/);
  await revealsNothing(preview('stranger'), /^LINK_ALREADY_USED\|/);
  assert.equal((await preview('seller')).amount, 5000);
  assert.equal((await preview('buyer')).amount, 5000);
});

test('a bank-account deal can only be declined by the account’s owner', async () => {
  bankDeal();
  await assert.rejects(cancelAction(db.client(), 'stranger', 'declineInvitation', { shortCode: code }), /DEAL_NOT_FOR_YOU/);
  ownersAccount();
  await assert.rejects(cancelAction(db.client(), 'stranger', 'declineInvitation', { shortCode: code }), /DEAL_NOT_FOR_YOU/);
  assert.equal(db.table('Agreement').get('b')!.status, 'AWAITING_RECIPIENT');
  const r: any = await cancelAction(db.client(), 'seller', 'declineInvitation', { shortCode: code });
  assert.equal(r.declined, true);
  assert.equal(db.table('Agreement').get('b')!.status, 'REJECTED');
});

test('an accepted deal cannot be declined by anyone not on it', async () => {
  acceptedOffer({ status: 'AWAITING_RECIPIENT' });
  await assert.rejects(cancelAction(db.client(), 'stranger', 'declineInvitation', { shortCode: code }), /LINK_ALREADY_USED/);
  db.tables.get('Agreement')!.clear();
  db.seed('Agreement', { id: 'r', shortCode: code, initiatorId: 'seller', recipientId: 'seller', senderId: 'buyer', initiatorRole: 'RECIPIENT',
    status: 'AWAITING_FUNDING', acceptedAt: '2026-12-29T10:00:00.000Z', amount: 5000, currency: 'NGN', description: 'massage', participants: ['seller', 'buyer'] });
  await assert.rejects(cancelAction(db.client(), 'stranger', 'declineInvitation', { shortCode: code }), /LINK_ALREADY_USED/);
  assert.equal(db.table('Agreement').get('r')!.status, 'AWAITING_FUNDING');
});

test('a bank-account deal cannot be joined by someone who does not own the account', async () => {
  bankDeal();
  await assert.rejects(join('stranger'), /DEAL_NOT_FOR_YOU/);
  ownersAccount();
  await assert.rejects(join('stranger'), /DEAL_NOT_FOR_YOU/);
  const a = db.table('Agreement').get('b')!;
  assert.deepEqual(a.participants, ['buyer'], 'the stranger is not put on the deal');
  assert.equal(a.recipientId, undefined);
});

test('accepting is unchanged: the owner can, a stranger cannot, and an ordinary forwarded offer is open to anyone', async () => {
  bankDeal();
  ownersAccount();
  await assert.rejects(acceptBuyerInvitation(db.client(), 'stranger', { shortCode: code }), /PAYOUT_MISMATCH/);
  assert.equal((await acceptBuyerInvitation(db.client(), 'seller', { shortCode: code })).accepted, true);
  db.tables.get('Agreement')!.clear();
  db.seed('Agreement', { id: 'o', shortCode: code, initiatorId: 'buyer', senderId: 'buyer', initiatorRole: 'SENDER', status: 'AWAITING_RECIPIENT',
    amount: 5000, currency: 'NGN', description: 'massage', category: 'SERVICES', disbursementType: 'ONE_TIME', participants: ['buyer'] });
  db.seed('PayoutDestination', { accountNumber: '2222222222', bankCode: '044', currency: 'NGN', bankName: 'Access Bank', accountName: 'Sam Bello', userId: 'stranger' });
  const r = await acceptBuyerInvitation(db.client(), 'stranger', { shortCode: code, payoutAccountNumber: '2222222222', payoutBankCode: '044' });
  assert.equal(r.accepted, true);
});
