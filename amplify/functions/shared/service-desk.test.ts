import test from 'node:test';
import assert from 'node:assert/strict';
import { dealTime, deskRows, firstName, lagosMidnight, lagosWeekStart, moneySummary } from './service-desk';

// Tue 8 Dec 2026, 14:00 in Lagos.
const now = Date.parse('2026-12-08T13:00:00Z');

test('Lagos days and weeks start at Lagos midnight', () => {
  assert.equal(new Date(lagosMidnight(now)).toISOString(), '2026-12-07T23:00:00.000Z');
  assert.equal(new Date(lagosWeekStart(now)).toISOString(), '2026-12-06T23:00:00.000Z'); // Monday 7 Dec
  assert.equal(new Date(lagosMidnight(Date.parse('2026-12-08T23:30:00Z'))).toISOString(), '2026-12-08T23:00:00.000Z');
});

test('a booking happens at its start; an order at its collection or ready day', () => {
  assert.deepEqual(dealTime({ bookingStartsAt: '2026-12-08T14:30:00.000Z' }), { at: '2026-12-08T14:30:00.000Z', kind: 'BOOKING' });
  assert.deepEqual(dealTime({ orderTerms: JSON.stringify({ kind: 'DEPOSIT', collectionDate: '2026-12-19', collectionTime: '10:00' }) }), { at: '2026-12-19T09:00:00.000Z', kind: 'ORDER' });
  assert.deepEqual(dealTime({ orderTerms: { kind: 'STAGED', readyDate: '2026-12-19' } }), { at: '2026-12-19T08:00:00.000Z', kind: 'ORDER' });
  assert.equal(dealTime({ description: 'phone' }), null);
  assert.equal(dealTime({ orderTerms: '{bad' }), null);
});

test('the desk lists the seller’s bookings in the window, paid or not, soonest first', () => {
  const base = { recipientId: 'seller', senderId: 'b1', currency: 'NGN' };
  const rows = deskRows([
    { ...base, id: 'a', shortCode: 'A', status: 'FUNDED', amount: 3000, description: 'Fade · 8 Dec 2026, 5:00 pm WAT\nterms', bookingStartsAt: '2026-12-08T16:00:00.000Z' },
    { ...base, id: 'b', shortCode: 'B', status: 'AWAITING_FUNDING', amount: 2000, description: 'Low cut', bookingStartsAt: '2026-12-08T14:30:00.000Z' },
    { ...base, id: 'c', shortCode: 'C', status: 'FUNDED', amount: 3000, description: 'Fade', bookingStartsAt: '2026-12-08T17:30:00.000Z', bookingReminderStage: 'DAY_BEFORE' },
    { ...base, id: 'd', shortCode: 'D', status: 'CANCELLED', amount: 3000, description: 'Fade', bookingStartsAt: '2026-12-08T15:00:00.000Z' },
    { ...base, id: 'e', shortCode: 'E', status: 'FUNDED', amount: 3000, description: 'Fade', bookingStartsAt: '2026-12-09T15:00:00.000Z' },
    { ...base, recipientId: 'other', id: 'f', shortCode: 'F', status: 'FUNDED', amount: 3000, description: 'Fade', bookingStartsAt: '2026-12-08T15:00:00.000Z' },
    { ...base, id: 'g', shortCode: 'G', status: 'IN_PROGRESS', amount: 45000, description: 'Cake', orderTerms: { kind: 'DEPOSIT', deposit: 22500, collectionDate: '2026-12-08', collectionTime: '19:00' } },
  ], 'seller', lagosMidnight(now), lagosMidnight(now) + 86_400_000, new Map([['b1', 'Emeka']]));
  assert.deepEqual(rows.map(r => [r.id, r.paid, r.state]), [['b', false, 'WAITING'], ['a', true, 'CONFIRMED'], ['c', true, 'REMINDED'], ['g', true, 'CONFIRMED']]);
  assert.equal(rows[1].item, 'Fade');
  assert.equal(rows[1].customer, 'Emeka');
  assert.equal(rows[3].deposit, 22500);
  assert.equal(rows[3].kind, 'ORDER');
});

test('money made counts this Lagos week’s payouts by weekday; held counts open deals', () => {
  const s = moneySummary([
    { amount: 3000, at: '2026-12-08T10:00:00.000Z', agreementId: 'a', customer: 'b1' },
    { amount: 8000, at: '2026-12-07T09:00:00.000Z', agreementId: 'b', customer: 'b2' },
    { amount: 5000, at: '2026-12-06T09:00:00.000Z', agreementId: 'c', customer: 'b3' }, // last week
  ], [
    { status: 'FUNDED', amount: 3000 }, { status: 'READY_FOR_RELEASE', amount: 2000 }, { status: 'AWAITING_FUNDING', amount: 9000 },
    { status: 'FUNDED', amount: 1000, serviceKind: 'RIDER_DELIVERY' },
  ], now);
  assert.equal(s.madeToday, 3000);
  assert.equal(s.madeWeek, 11000);
  assert.equal(s.customersWeek, 2);
  assert.deepEqual(s.days, [8000, 3000, 0, 0, 0, 0, 0]);
  assert.equal(s.held, 5000);
  assert.equal(s.heldCount, 2);
});

test('a customer is shown by first name only', () => {
  assert.equal(firstName({ legalFirstName: 'Amaka Grace', lastName: 'Obi' }), 'Amaka');
  assert.equal(firstName({ firstName: 'Pending' }), null);
  assert.equal(firstName(null), null);
});
