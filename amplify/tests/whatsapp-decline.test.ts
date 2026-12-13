import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// Declining on WhatsApp does what the app does: an invitation this person hasn't accepted is declined without joining
// it (declineInvitation); a deal they are already in is cancelled (cancelNow).

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { act } = await import('../functions/whatsapp-assistant/handler');

const code = 'ABCD-EFGH-JKLM';
const activitiesFor = (userId: string) => [...db.table('Activity').values()].filter((r: any) => r.userId === userId);

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', firstName: 'Ada', lastName: 'Obi', kycTier: 'PHONE', lifetimeVolume: 0, reservedVolume: 0 });
  db.seed('User', { id: 'seller', firstName: 'Tolu', lastName: 'Ade', kycTier: 'PHONE', lifetimeVolume: 0, reservedVolume: 0, phoneNumber: '+2348030000000' });
});

test('a seller declines a buyer’s unaccepted offer on WhatsApp: declined without joining, buyer told, no money moved', async () => {
  db.seed('Agreement', { id: 'o', shortCode: code, initiatorId: 'buyer', senderId: 'buyer', recipientId: 'seller', initiatorRole: 'SENDER', status: 'AWAITING_RECIPIENT',
    amount: 20_000, currency: 'NGN', description: 'Shoes', participants: ['buyer', 'seller'] });
  const reply = await act('seller', 'decline', db.table('Agreement').get('o'));
  assert.match(reply, /was declined\. We’ve told Ada\. No money moved\./, 'the buyer is named, not "the other person"');
  const a = db.table('Agreement').get('o')!;
  assert.equal(a.status, 'REJECTED');
  assert.equal(a.statusReason, 'DECLINED');
  const told = activitiesFor('buyer');
  assert.equal(told.length, 1);
  assert.match(told[0].heading, /Offer declined/);
  assert.match(told[0].supportingText ?? '', /Declined on WhatsApp/);
});

test('the person who made the deal declining on WhatsApp cancels it instead (cancelNow)', async () => {
  db.seed('Agreement', { id: 'm', shortCode: code, initiatorId: 'buyer', senderId: 'buyer', recipientId: 'seller', initiatorRole: 'SENDER', status: 'AWAITING_RECIPIENT',
    amount: 20_000, currency: 'NGN', description: 'Shoes', participants: ['buyer', 'seller'] });
  const reply = await act('buyer', 'decline', db.table('Agreement').get('m'));
  assert.match(reply, /was cancelled\. If any money was paid, it’s coming back\./);
  const a = db.table('Agreement').get('m')!;
  assert.equal(a.status, 'CANCELLED');
  assert.notEqual(a.statusReason, 'DECLINED');
});

test('an accepted, unpaid deal declined by the seller on WhatsApp goes through cancelNow, not the invitation path', async () => {
  db.seed('Agreement', { id: 'f', shortCode: code, initiatorId: 'buyer', senderId: 'buyer', recipientId: 'seller', initiatorRole: 'SENDER', status: 'AWAITING_FUNDING',
    amount: 20_000, currency: 'NGN', description: 'Shoes', participants: ['buyer', 'seller'] });
  const reply = await act('seller', 'decline', db.table('Agreement').get('f'));
  assert.match(reply, /was declined\. If any money was paid, it’s coming back\./);
  const a = db.table('Agreement').get('f')!;
  assert.ok(['CANCELLED', 'REJECTED'].includes(a.status), a.status);
});
