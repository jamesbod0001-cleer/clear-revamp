import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { retainerReminderAction, runRetainerReminders, retainerAgreementId, retainerAlertTarget } from '../functions/shared/retainer-reminders';

const optedIn = '2026-11-20T12:00:00.000Z';
const december = '2026-11-30T23:00:00.000Z';
function setup() {
  const db = new FakeDb();
  const buyer = db.seed('User', { id: 'buyer' });
  db.seed('User', { id: 'seller' });
  const link = db.seed('PaymentLink', { id: 'monthly-design', ownerId: 'seller', handle: 'ada', slug: 'design',
    title: 'Design support', active: true, amount: 4200, monthlyRetainer: true });
  return { client: db.client(), db, link, buyer };
}

test('monthly payment reminders follow Nigeria months and never create a payment', async () => {
  const { db, client, buyer, link } = setup();
  const go = (action: string) => retainerReminderAction(client, buyer, action, link.id, optedIn);
  assert.deepEqual(await go('retainerReminderStatus'), { enabled: false });
  await Promise.all([go('startRetainerReminder'), go('startRetainerReminder')]);
  await runRetainerReminders(client, '2026-11-30T22:59:59.000Z');
  assert.equal(db.rows('Activity').length, 0);
  await Promise.all([runRetainerReminders(client, december), runRetainerReminders(client, december)]);
  const [activity] = db.rows('Activity');
  assert.equal(db.rows('Activity').length, 1);
  assert.deepEqual(retainerAlertTarget(activity.entityId), { handle: 'ada', slug: 'design' });
  assert.equal(activity.userId, buyer.id);
  assert.equal(db.rows('Transaction').length, 0);
  assert.equal(db.rows('Agreement').length, 0);
  await go('stopRetainerReminder');
  await runRetainerReminders(client, '2027-01-02T09:00:00.000Z');
  assert.equal(db.rows('Activity').length, 1);
});

test('reminders skip paid months, months with pending payments and disabled links', async () => {
  const { db, client, buyer, link } = setup();
  await retainerReminderAction(client, buyer, 'startRetainerReminder', link.id, optedIn);
  db.seed('Agreement', { id: retainerAgreementId(link.id, buyer.id, '2026-12'), status: 'FUNDED' });
  await runRetainerReminders(client, december);
  const january = retainerAgreementId(link.id, buyer.id, '2027-01');
  db.seed('Agreement', { id: january, status: 'AWAITING_FUNDING' });
  db.seed('Transaction', { id: 'pending', agreementId: january, status: 'PENDING' });
  await runRetainerReminders(client, '2027-01-02T09:00:00.000Z');
  db.seed('PaymentLink', { ...link, active: false });
  await runRetainerReminders(client, '2027-02-02T09:00:00.000Z');
  assert.equal(db.rows('Activity').length, 0);
  assert.deepEqual(await retainerReminderAction(client, buyer, 'retainerReminderStatus', link.id), { enabled: false });
});
