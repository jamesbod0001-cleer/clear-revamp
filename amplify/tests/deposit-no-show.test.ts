import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// Dep-7 · the customer didn't come: late customers are messaged, the seller is told, the order stays open until the
// hold time, then closes as CUSTOMER_NO_SHOW so only the held balance goes back. Anything unusual is left for staff.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { depositTimes, noShowState, closeNoShow, sweepDepositNoShows } = await import('../functions/shared/deposit-no-show');

// Collection on 16 Dec 2026 at 10:00 Lagos (09:00 UTC). Late from 12:00 Lagos; open until 18:00 Lagos (17:00 UTC).
const at = (lagos: string) => Date.parse(`2026-12-16T${lagos}:00+01:00`);
const terms = { kind: 'DEPOSIT', order: 'cake', percent: 50, deposit: 22_500, startDate: '2026-12-14', collectionDate: '2026-12-16', collectionTime: '10:00' };

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'amaka', firstName: 'Amaka' });
  db.seed('User', { id: 'bimbo', firstName: 'Bimbo' });
  db.seed('Agreement', { id: 'a1', shortCode: 'CAKE-0001', amount: 45_000, currency: 'NGN', status: 'IN_PROGRESS', senderId: 'amaka', recipientId: 'bimbo',
    participants: ['amaka', 'bimbo'], disbursementType: 'MILESTONES', orderTerms: JSON.stringify(terms) });
  db.seed('Milestone', { id: 'm1', agreementId: 'a1', order: 1, amount: 22_500, status: 'RELEASED', expectedReleaseDate: '2026-12-14' });
  db.seed('Milestone', { id: 'm2', agreementId: 'a1', order: 2, amount: 22_500, status: 'IN_PROGRESS', expectedReleaseDate: '2026-12-16' });
  db.seed('Payout', { id: 'p1', agreementId: 'a1', milestoneId: 'm1', amount: 22_500, status: 'SUCCESSFUL' });
});
const agreement = () => db.table('Agreement').get('a1')!;
const nudges = () => db.rows('Activity').filter(r => r.userId === 'amaka' && r.heading === 'Your order is waiting');

test('the times follow the order: late 2 hours after collection, open until 6 PM Lagos', () => {
  const t = depositTimes(agreement())!;
  assert.equal(t.lateAt, at('12:00'));
  assert.equal(t.closeAt, at('18:00'));
  // Collected late in the afternoon: the customer still gets the next afternoon.
  const late = depositTimes({ orderTerms: JSON.stringify({ ...terms, collectionTime: '16:30' }) })!;
  assert.equal(late.closeAt, Date.parse('2026-12-17T18:00:00+01:00'));
  // No time agreed: nobody is chased, and it may close the day after.
  const noTime = depositTimes({ orderTerms: JSON.stringify({ ...terms, collectionTime: undefined }) })!;
  assert.equal(noTime.lateAt, null);
  assert.equal(noTime.closeAt, Date.parse('2026-12-17T18:00:00+01:00'));
  assert.equal(depositTimes({ orderTerms: JSON.stringify({ kind: 'STAGED' }) }), null);
});

test('a late customer is messaged up to 3 times, an hour apart; the seller is told once; nothing closes before 6 PM', async () => {
  await sweepDepositNoShows(db.client(), at('11:59'));
  assert.equal(nudges().length, 0, 'not late yet');
  await sweepDepositNoShows(db.client(), at('12:05'));
  await sweepDepositNoShows(db.client(), at('12:10'));
  assert.equal(nudges().length, 1, 'once per hour');
  assert.equal(db.rows('Activity').filter(r => r.userId === 'bimbo' && r.heading === 'Your customer hasn’t come').length, 1);
  await sweepDepositNoShows(db.client(), at('14:30'));
  await sweepDepositNoShows(db.client(), at('16:00'));
  assert.equal(nudges().length, 3, 'never more than three');
  const s = (await noShowState(db.client(), agreement(), at('16:00')))!;
  assert.equal(s.late, true);
  assert.equal(s.nudges.length, 3);
  assert.equal(s.canClose, false);
  await assert.rejects(closeNoShow(db.client(), agreement(), 'bimbo', 'bimbo', at('17:59')), /TOO_EARLY/);
  assert.equal(agreement().status, 'IN_PROGRESS');
});

test('after 6 PM an unanswered order closes as not collected: the seller keeps the deposit, the rest goes back', async () => {
  await sweepDepositNoShows(db.client(), at('12:05'));
  await sweepDepositNoShows(db.client(), at('18:05'));
  assert.equal(agreement().status, 'CANCELLED');
  assert.equal(agreement().cancelReason, 'CUSTOMER_NO_SHOW');
  assert.ok(db.rows('Activity').some(r => r.userId === 'amaka' && r.heading === 'Order closed · not collected'));
  assert.ok(db.rows('Activity').some(r => r.userId === 'bimbo' && r.heading === 'Order closed'));
});

test('a customer who answers in the chat keeps the order open for the seller to decide', async () => {
  await sweepDepositNoShows(db.client(), at('12:05'));
  db.seed('AgreementMessage', { id: 'msg', agreementId: 'a1', senderId: 'amaka', kind: 'TEXT', body: 'Coming at 7', createdAt: new Date(at('12:30')).toISOString() });
  await sweepDepositNoShows(db.client(), at('13:30'));
  assert.equal(nudges().length, 1, 'no more messages once she answered');
  await sweepDepositNoShows(db.client(), at('18:05'));
  assert.equal(agreement().status, 'IN_PROGRESS', 'not closed on its own');
  // The seller can still close it themselves after the hold time.
  await closeNoShow(db.client(), agreement(), 'bimbo', 'bimbo', at('18:30'));
  assert.equal(agreement().cancelReason, 'CUSTOMER_NO_SHOW');
});

test('fails closed: no close while the deposit isn’t paid out (staff are told once), the balance was asked for, or a dispute is open', async () => {
  db.seed('Payout', { ...db.table('Payout').get('p1')!, status: 'PENDING' });
  await sweepDepositNoShows(db.client(), at('18:05'));
  await sweepDepositNoShows(db.client(), at('18:10'));
  assert.equal(agreement().status, 'IN_PROGRESS');
  assert.equal(db.rows('ExceptionCase').length, 1);
  await assert.rejects(closeNoShow(db.client(), agreement(), 'bimbo', 'bimbo', at('18:30')), /DEPOSIT_NOT_PAID/);
  db.seed('Payout', { ...db.table('Payout').get('p1')!, status: 'SUCCESSFUL' });
  db.seed('Milestone', { ...db.table('Milestone').get('m2')!, status: 'READY_FOR_RELEASE' });
  await assert.rejects(closeNoShow(db.client(), agreement(), 'bimbo', 'bimbo', at('18:30')), /CANT_CLOSE/, 'she came and the balance was asked for');
  db.seed('Milestone', { ...db.table('Milestone').get('m2')!, status: 'IN_PROGRESS' });
  db.seed('Agreement', { ...agreement(), activeDisputeId: 'd1' });
  await assert.rejects(closeNoShow(db.client(), agreement(), 'bimbo', 'bimbo', at('18:30')), /CANT_CLOSE/);
  await assert.rejects(closeNoShow(db.client(), { ...agreement(), activeDisputeId: null }, 'amaka', 'amaka', at('18:30')), /Only the seller/);
});
