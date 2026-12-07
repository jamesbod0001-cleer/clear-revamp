import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { cancelAction } = await import('../functions/shared/cancel');
const { v6Action } = await import('../functions/growth-action/v6-actions');

const code = 'ABCD-EFGH-JKLM';
const activitiesFor = (userId: string) => [...db.table('Activity').values()].filter((r: any) => r.userId === userId);

beforeEach(() => {
  db.tables.clear();
  // Way over any account limit: saying no must never be refused for limits.
  db.seed('User', { id: 'buyer', firstName: 'Ada', lastName: 'Obi', kycTier: 'PHONE', lifetimeVolume: 0 });
  db.seed('User', { id: 'seller', firstName: 'Tolu', lastName: 'Ade', kycTier: 'PHONE', lifetimeVolume: 0, phoneNumber: '+2348030000000' });
  db.seed('User', { id: 'stranger', firstName: 'Sam', lastName: 'Eze', kycTier: 'PHONE', lifetimeVolume: 0, phoneNumber: '+2348039999999' });
});

test('a buyer declines a seller’s request: not joined, no limit check, ends REJECTED with a reason, seller told', async () => {
  db.seed('Agreement', { id: 'r', shortCode: code, initiatorId: 'seller', recipientId: 'seller', initiatorRole: 'RECIPIENT', status: 'AWAITING_FUNDING',
    amount: 50_000_000, currency: 'NGN', description: 'Wig', participants: ['seller'] });
  const r: any = await cancelAction(db.client(), 'buyer', 'declineInvitation', { shortCode: code, reason: 'Found it cheaper' });
  assert.equal(r.declined, true);
  const a = db.table('Agreement').get('r')!;
  assert.equal(a.status, 'REJECTED');
  assert.equal(a.cancelReason, 'UNPAID');
  assert.equal(a.statusReason, 'DECLINED');
  assert.ok(a.cancelledAt);
  // Never joined: not a participant, not the buyer on the deal, no "accepted" link event.
  assert.deepEqual(a.participants, ['seller']);
  assert.equal(a.senderId, undefined);
  assert.equal([...(db.table('LinkEvent')?.values() ?? [])].length, 0);
  const told = activitiesFor('seller');
  assert.equal(told.length, 1);
  assert.match(told[0].heading, /Request declined/);
  assert.match(told[0].supportingText, /Ada declined.*Found it cheaper/);
});

test('a seller declines a buyer’s offer before accepting; the buyer is told and it leaves the seller’s list', async () => {
  db.seed('Agreement', { id: 'o', shortCode: code, initiatorId: 'buyer', senderId: 'buyer', recipientId: 'seller', initiatorRole: 'SENDER', status: 'AWAITING_RECIPIENT',
    amount: 20_000, currency: 'NGN', description: 'Shoes', participants: ['buyer', 'seller'] });
  await cancelAction(db.client(), 'seller', 'declineInvitation', { shortCode: code });
  const a = db.table('Agreement').get('o')!;
  assert.equal(a.status, 'REJECTED');
  assert.equal(a.statusReason, 'DECLINED');
  const told = activitiesFor('buyer');
  assert.equal(told.length, 1);
  assert.match(told[0].heading, /Offer declined/);
});

test('the deal maker, a paid deal, an accepted offer and a forwarded locked link cannot decline', async () => {
  db.seed('Agreement', { id: 'o', shortCode: code, initiatorId: 'buyer', senderId: 'buyer', initiatorRole: 'SENDER', status: 'AWAITING_RECIPIENT',
    amount: 20_000, currency: 'NGN', description: 'Shoes', participants: ['buyer'], linkLocked: true, invitedPhone: '+2348030000000' });
  await assert.rejects(cancelAction(db.client(), 'buyer', 'declineInvitation', { shortCode: code }), /CANNOT_DECLINE_OWN/);
  await assert.rejects(cancelAction(db.client(), 'stranger', 'declineInvitation', { shortCode: code }), /LINK_LOCKED_TO_OTHER_NUMBER/);
  db.seed('Transaction', { id: 't', agreementId: 'o', type: 'CHARGE', status: 'SUCCESSFUL', amount: 20_000 });
  await assert.rejects(cancelAction(db.client(), 'seller', 'declineInvitation', { shortCode: code }), /ALREADY_PAID/);
  db.table('Transaction').clear();
  Object.assign(db.table('Agreement').get('o')!, { recipientId: 'seller', acceptedAt: new Date().toISOString(), status: 'AWAITING_FUNDING' });
  await assert.rejects(cancelAction(db.client(), 'seller', 'declineInvitation', { shortCode: code }), /CHANGED/);
  assert.equal(db.table('Agreement').get('o')!.status, 'AWAITING_FUNDING');
  // The invited number can still say no while it is open.
  Object.assign(db.table('Agreement').get('o')!, { recipientId: undefined, acceptedAt: undefined, status: 'AWAITING_RECIPIENT' });
  await cancelAction(db.client(), 'seller', 'declineInvitation', { shortCode: code });
  assert.equal(db.table('Agreement').get('o')!.status, 'REJECTED');
});

test('a receipt is only offered when money was paid', async () => {
  db.seed('Agreement', { id: 'c', shortCode: code, initiatorId: 'seller', recipientId: 'seller', senderId: 'buyer', initiatorRole: 'RECIPIENT', status: 'REJECTED',
    amount: 20_000, currency: 'NGN', description: 'Shoes', participants: ['buyer', 'seller'] });
  await assert.rejects(v6Action(db.client(), { id: 'buyer' }, 'buyer', 'receipt', { agreementId: 'c' }), /NO_RECEIPT/);
  db.seed('Transaction', { id: 't', agreementId: 'c', type: 'CHARGE', status: 'SUCCESSFUL', amount: 20_000, createdAt: new Date().toISOString() });
  const r: any = await v6Action(db.client(), { id: 'buyer' }, 'buyer', 'receipt', { agreementId: 'c' });
  assert.equal(r.direction, 'OUT');
});
