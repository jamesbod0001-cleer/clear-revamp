import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { runBookingReminders } from '../functions/evaluate-deadlines/booking-reminders';

const starts = '2026-10-20T10:00:00.000Z';
const early = Date.parse('2026-10-18T10:00:00.000Z');
const soon = Date.parse('2026-10-20T08:00:00.000Z');

function seed(enabled: boolean) {
  const db = new FakeDb();
  db.seed('User', { id: 'seller', bookingReminders: enabled });
  const booking = { id: 'booking', status: 'FUNDED', senderId: 'buyer', recipientId: 'seller',
    participants: ['buyer', 'seller'], bookingStartsAt: starts };
  db.seed('Agreement', booking);
  return { db, booking, client: db.client() };
}

test('Autopilot sends one 48-hour and one 2-hour reminder to the buyer even if sweeps overlap', async () => {
  const { db, client } = seed(true);
  await runBookingReminders(client, early - 1);
  assert.equal(db.rows('Activity').length, 0);
  await Promise.all([runBookingReminders(client, early), runBookingReminders(client, early)]);
  await runBookingReminders(client, early + 1);
  assert.equal(db.rows('Activity').length, 1);
  assert.match(db.rows('Activity')[0].supportingText, /11:00.*Nigeria time/);
  assert.equal(db.rows('Activity')[0].userId, 'buyer');
  assert.equal(db.rows('Activity')[0].entityId, 'booking');
  await runBookingReminders(client, soon);
  await runBookingReminders(client, Date.parse(starts) - 1);
  assert.deepEqual(db.rows('Activity').map(activity => activity.heading), ['Booking reminder', 'Your booking starts soon']);
});

test('booking reminders skip opt-outs, disputes and expired bookings and catch up with only the current reminder', async () => {
  const { db, client, booking } = seed(false);
  await runBookingReminders(client, early);
  assert.equal(db.rows('Activity').length, 0);
  db.seed('User', { id: 'seller', bookingReminders: true });
  db.seed('Agreement', { ...booking, status: 'DISPUTED' });
  await runBookingReminders(client, soon);
  db.seed('Agreement', { ...booking, status: 'IN_PROGRESS' });
  await runBookingReminders(client, Date.parse(starts));
  assert.equal(db.rows('Activity').length, 0);
  await runBookingReminders(client, soon);
  assert.deepEqual(db.rows('Activity').map(activity => activity.heading), ['Your booking starts soon']);
});
