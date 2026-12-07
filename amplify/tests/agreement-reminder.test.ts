import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { sendPendingAgreementReminder } from '../functions/shared/agreement-reminder';
const db = new FakeDb();
beforeEach(() => {
 db.tables.clear();
 db.seed('Agreement', { id: 'a', status: 'AWAITING_FUNDING', initiatorId: 'buyer', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], description: 'Test item' });
});
const send = (sub = 'seller', client: any = db.client()) => sendPendingAgreementReminder(client, sub, 'a', 'Test');
test('accepted seller can remind the buyer even when buyer created agreement', async () => {
 await send(); assert.equal(db.rows('Activity')[0].userId, 'buyer');
 assert.match(db.rows('Activity')[0].supportingText, /payment/);
 assert.ok(db.rows('Agreement')[0].lastReminderAt);
});
test('buyer waiting for acceptance reminds seller', async () => {
 db.rows('Agreement')[0].status = 'AWAITING_RECIPIENT';
 await send('buyer'); assert.equal(db.rows('Activity')[0].userId, 'seller');
});
test('seller-created invitation reminds the buyer', async () => {
 Object.assign(db.rows('Agreement')[0], { status: 'AWAITING_RECIPIENT', initiatorId: 'seller' });
 await send(); assert.equal(db.rows('Activity')[0].userId, 'buyer');
});
test('party owing the next action and outsiders cannot send reminder', async () => {
 await assert.rejects(send('buyer'), /REMINDER_NOT_YOUR_TURN/);
 await assert.rejects(send('stranger'), /NOT_FOUND/);
 assert.equal(db.rows('Activity').length, 0);
});
test('funded and ended agreements cannot be reminded', async () => {
 for (const status of ['FUNDED', 'IN_PROGRESS', 'CANCELLED', 'RELEASED', 'DISPUTED']) {
  db.rows('Agreement')[0].status = status; await assert.rejects(send(), /NOT_PENDING/);
 }
});
test('cooldown and simultaneous requests produce one activity', async () => {
 const results = await Promise.allSettled([send(), send()]);
 assert.equal(results.filter(r => r.status === 'fulfilled').length, 1);
 assert.equal(db.rows('Activity').length, 1);
 await assert.rejects(send(), /TOO_SOON/);
});
test('failed notification is not successful and can be retried', async () => {
 const base: any = db.client();
 const client = { ...base, models: new Proxy(base.models, { get: (t, key) => key === 'Activity' ? { create: async () => ({ errors: [{ message: 'Unavailable' }] }) } : t[key as string] }) };
 await assert.rejects(send('seller', client), /REMINDER_UNAVAILABLE/);
 assert.equal(db.rows('Agreement')[0].lastReminderAt, null);
 await send(); assert.equal(db.rows('Activity').length, 1);
});
test('missing recipient never reports success or consumes cooldown', async () => {
 Object.assign(db.rows('Agreement')[0], { status: 'AWAITING_RECIPIENT', recipientId: null, participants: ['buyer'] });
 await assert.rejects(send('buyer'), /REMINDER_NO_RECIPIENT/);
 assert.equal(db.rows('Agreement')[0].lastReminderAt, undefined);
});

test('Autopilot sends one opted-in payment-link reminder, and skips a payment in progress', async () => {
 const { sweepCancellations } = await import('../functions/shared/cancel');
 db.seed('User', { id: 'seller', paymentLinkReminders: false });
 Object.assign(db.rows('Agreement')[0], {
  acceptedAt: new Date(Date.now() - 3 * 3_600_000).toISOString(),
  payBy: new Date(Date.now() + 3_600_000).toISOString(),
  paymentLinkId: 'pay-link',
 });
 await sweepCancellations(db.client());
 assert.equal(db.rows('Activity').length, 0);

 db.seed('User', { id: 'seller', paymentLinkReminders: true });
 db.seed('Transaction', { id: 'started', agreementId: 'a', status: 'PENDING' });
 await sweepCancellations(db.client());
 assert.equal(db.rows('Activity').length, 0);
 db.table('Transaction').delete('started');

 await Promise.all([sweepCancellations(db.client()), sweepCancellations(db.client())]);
 await sweepCancellations(db.client());
 assert.equal(db.rows('Activity').length, 1);
 assert.equal(db.rows('Activity')[0].userId, 'buyer');
 assert.match(db.rows('Activity')[0].supportingText, /check the details and pay if you still want it/);
});

test('Autopilot also follows up on an unpaid storefront checkout', async () => {
 const { sweepCancellations } = await import('../functions/shared/cancel');
 db.seed('User', { id: 'seller', paymentLinkReminders: true });
 Object.assign(db.rows('Agreement')[0], {
  storefrontListingId: 'listing',
  acceptedAt: new Date(Date.now() - 3 * 3_600_000).toISOString(),
  payBy: new Date(Date.now() + 3_600_000).toISOString(),
 });
 await Promise.all([sweepCancellations(db.client()), sweepCancellations(db.client())]);
 assert.equal(db.rows('Activity').length, 1);
 assert.equal(db.rows('Activity')[0].userId, 'buyer');
});
