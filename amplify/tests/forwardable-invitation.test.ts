import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { acceptBuyerInvitation } = await import('../functions/shared/cancel');
const { handler: preview } = await import('../functions/preview-agreement/handler');
const code = 'ABCD-EFGH-JKLM';
const request = { shortCode: code, payoutAccountNumber: '0123456789', payoutBankCode: '058' };
beforeEach(() => {
 db.tables.clear();
 db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Okafor', kycTier: 'PHONE', lifetimeVolume: 0 });
 db.seed('User', { id: 'other', firstName: 'Other', lastName: 'Bello', kycTier: 'PHONE', lifetimeVolume: 0 });
 db.seed('Agreement', { id: 'a', shortCode: code, initiatorId: 'buyer', senderId: 'buyer', recipientId: 'wrong-user', initiatorRole: 'SENDER', status: 'AWAITING_RECIPIENT', amount: 1000, currency: 'NGN', participants: ['buyer', 'wrong-user'], recipientAccountNumber: 'old-bank', recipientBankCode: '044', linkLocked: true, invitedPhone: '+12025550199' });
 db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', currency: 'NGN', accountName: 'Seller Okafor', userId: 'seller' });
});
test('forwarded unpaid buyer invitation binds only on seller acceptance with their own bank', async () => {
 const r = await acceptBuyerInvitation(db.client(), 'seller', request);
 assert.equal(r.accepted, true);
 const a = db.table('Agreement').get('a')!;
 assert.equal(a.recipientId, 'seller'); assert.equal(a.recipientAccountNumber, '0123456789');
 assert.deepEqual(a.participants, ['buyer', 'seller']); assert.equal(a.status, 'AWAITING_FUNDING'); assert.ok(a.acceptedAt);
 await assert.rejects(acceptBuyerInvitation(db.client(), 'other', request), /LINK_ALREADY_USED/);
});
test('wrong bank or merely reviewing does not consume or reassign the invitation', async () => {
 const original = structuredClone(db.table('Agreement').get('a'));
 await assert.rejects(acceptBuyerInvitation(db.client(), 'other', request), /PAYOUT_REQUIRED/);
 assert.deepEqual(db.table('Agreement').get('a'), original);
});
test('revoked, expired, funded and self-created invitations cannot be claimed', async () => {
 const a = db.table('Agreement').get('a')!;
 a.linkRevokedAt = new Date().toISOString(); await assert.rejects(acceptBuyerInvitation(db.client(), 'seller', request), /LINK_EXPIRED/);
 delete a.linkRevokedAt; a.status = 'FUNDED'; await assert.rejects(acceptBuyerInvitation(db.client(), 'seller', request), /LINK_UNAVAILABLE/);
 a.status = 'AWAITING_RECIPIENT'; await assert.rejects(acceptBuyerInvitation(db.client(), 'buyer', request), /CANNOT_JOIN_OWN_AGREEMENT/);
});
test('legacy payment prevents substituting another seller', async () => {
 db.seed('Transaction', { id: 't', agreementId: 'a', type: 'CHARGE', status: 'SUCCESSFUL', amount: 1000 });
 await assert.rejects(acceptBuyerInvitation(db.client(), 'seller', request), /LINK_UNAVAILABLE/);
 assert.equal(db.table('Agreement').get('a')!.recipientId, 'wrong-user');
});

test('simultaneous sellers cannot both accept and replace the winning payout', async () => {
 db.seed('PayoutDestination', { accountNumber: '9876543210', bankCode: '058', currency: 'NGN', accountName: 'Other Bello', userId: 'other' });
 const results = await Promise.allSettled([
  acceptBuyerInvitation(db.client(), 'seller', request),
  acceptBuyerInvitation(db.client(), 'other', { ...request, payoutAccountNumber: '9876543210' }),
 ]);
 assert.equal(results.filter(r => r.status === 'fulfilled').length, 1);
 const a = db.table('Agreement').get('a')!;
 assert.equal(a.recipientAccountNumber, a.recipientId === 'seller' ? '0123456789' : '9876543210');
});

test('milestone setup failure stays unfundable and the accepting seller can resume safely', async () => {
 const a = db.table('Agreement').get('a')!; a.disbursementType = 'MILESTONES';
 db.seed('Milestone', { id: 'm', agreementId: 'a', participants: ['buyer', 'wrong-user'] });
 const base: any = db.client(); const milestone = base.models.Milestone;
 const failing = { ...base, models: new Proxy(base.models, { get: (target, key) => key === 'Milestone' ? { ...milestone, update: async () => ({ errors: [{ message: 'temporary' }] }) } : target[key as string] }) };
 await assert.rejects(acceptBuyerInvitation(failing, 'seller', request), /INVITATION_SETUP_PENDING/);
 const partial = db.table('Agreement').get('a')!;
 assert.equal(partial.status, 'AWAITING_RECIPIENT'); assert.equal(partial.recipientId, 'seller'); assert.ok(partial.acceptedAt);
 await acceptBuyerInvitation(base, 'seller', request);
 assert.equal(db.table('Agreement').get('a')!.status, 'AWAITING_FUNDING');
 assert.deepEqual(db.table('Milestone').get('m')!.participants, ['buyer', 'seller']);
});

test('opening and forwarding the link neither consumes it nor assigns the viewer', async () => {
 const before = structuredClone(db.table('Agreement').get('a'));
 for (const sub of ['other', 'seller']) {
  await preview({ arguments: { shortCode: code }, identity: { sub } } as any, {} as any, () => {});
 }
 const a = db.table('Agreement').get('a')!;
 assert.equal(a.linkOpenCount, 2); assert.equal(a.acceptedAt, undefined);
 assert.equal(a.recipientId, before!.recipientId); assert.deepEqual(a.participants, before!.participants);
 await acceptBuyerInvitation(db.client(), 'seller', request);
 assert.equal(db.table('Agreement').get('a')!.recipientId, 'seller');
});

test('a buyer cancellation after a partial acceptance cannot be reported as completed acceptance', async () => {
 const a = db.table('Agreement').get('a')!;
 Object.assign(a, { recipientId: 'seller', acceptedAt: new Date().toISOString(), status: 'CANCELLED' });
 await assert.rejects(acceptBuyerInvitation(db.client(), 'seller', request), /LINK_UNAVAILABLE/);
 assert.equal(db.table('Agreement').get('a')!.status, 'CANCELLED');
});

test('a pay-to-bank-account deal keeps the account the buyer named', async () => {
 const a = db.table('Agreement').get('a')!;
 Object.assign(a, { recipientId: undefined, participants: ['buyer'], recipientAccountNumber: '5555555555', recipientBankCode: '044', payoutLocked: true, expectedRecipientName: 'Ada Obi', linkLocked: false, invitedPhone: undefined });
 const original = structuredClone(a);
 // Someone else holding the link picks their own bank.
 await assert.rejects(acceptBuyerInvitation(db.client(), 'seller', request), /PAYOUT_MISMATCH/);
 // The named account is not registered to the person accepting.
 await assert.rejects(acceptBuyerInvitation(db.client(), 'seller', { shortCode: code, payoutAccountNumber: '5555555555', payoutBankCode: '044' }), /PAYOUT_MISMATCH/);
 // The named account belongs to them, but under a different name from the one the buyer checked.
 db.seed('PayoutDestination', { accountNumber: '5555555555', bankCode: '044', currency: 'NGN', accountName: 'Seller Person', userId: 'seller' });
 await assert.rejects(acceptBuyerInvitation(db.client(), 'seller', { shortCode: code }), /NAME_MISMATCH/);
 assert.deepEqual(db.table('Agreement').get('a'), original);
 db.table('PayoutDestination').clear();
 db.seed('PayoutDestination', { accountNumber: '5555555555', bankCode: '044', currency: 'NGN', accountName: 'OBI ADA', userId: 'seller' });
 const r = await acceptBuyerInvitation(db.client(), 'seller', { shortCode: code });
 assert.equal(r.accepted, true);
 const done = db.table('Agreement').get('a')!;
 assert.equal(done.recipientId, 'seller'); assert.equal(done.status, 'AWAITING_FUNDING');
 assert.equal(done.recipientAccountNumber, '5555555555'); assert.equal(done.recipientBankCode, '044');
});
test('another seller accepting a forwarded offer never gets the quoted seller’s pickup address or courier price', async () => {
 const a = db.table('Agreement').get('a')!;
 Object.assign(a, { amount: 3500, deliveryFee: 2500, deliveryFeeState: 'QUOTED', deliveryChoice: 'COURIER',
  deliveryQuote: JSON.stringify({ provider: 'fez', sellerId: 'quoted-seller', fee: 2500 }),
  deliveryPickup: JSON.stringify({ address: '12 Allen Avenue, Ikeja', phone: '+2348011111111' }) });
 await acceptBuyerInvitation(db.client(), 'seller', request);
 const after = db.table('Agreement').get('a')!;
 assert.equal(after.recipientId, 'seller');
 assert.equal(after.deliveryPickup ?? null, null, 'the first seller’s address is gone in the same write');
 assert.equal(after.deliveryQuote ?? null, null); assert.equal(after.deliveryFeeState ?? null, null);
 assert.equal(after.amount, 1000, 'the buyer pays for the item only until they choose delivery again');
 assert.equal(db.rows('Activity').filter((r: any) => r.userId === 'buyer' && r.heading === 'Choose delivery again').length, 1);
});
test('the quoted seller accepting keeps the courier price', async () => {
 const a = db.table('Agreement').get('a')!;
 Object.assign(a, { amount: 3500, deliveryFee: 2500, deliveryFeeState: 'QUOTED', deliveryQuote: JSON.stringify({ provider: 'fez', sellerId: 'seller', fee: 2500 }), deliveryPickup: '{"address":"x"}' });
 await acceptBuyerInvitation(db.client(), 'seller', request);
 const after = db.table('Agreement').get('a')!;
 assert.equal(after.deliveryFeeState, 'QUOTED'); assert.equal(after.amount, 3500); assert.equal(after.deliveryPickup, '{"address":"x"}');
});
