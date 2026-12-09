// Run: npx tsx --test amplify/tests/complaint.test.ts
// Complaint board: the number by text and email straight away; a person replies within 1 working day; resolved in 14 days.
import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { addWorkingDays, complaintNotice, fileComplaint } from '../functions/shared/complaint';
import { dispatchNotifications, mustReachEverywhere } from '../functions/shared/notification-dispatch';
import { RULES } from '../functions/shared/rules';

test('working days skip the weekend in Lagos', () => {
  // Friday 11 Dec 2026, 17:00 Lagos → Monday 14 Dec, 17:00 Lagos.
  assert.equal(addWorkingDays(new Date('2026-12-11T16:00:00Z'), 1).toISOString(), '2026-12-14T16:00:00.000Z');
  // Wednesday → Thursday.
  assert.equal(addWorkingDays(new Date('2026-12-09T09:00:00Z'), 1).toISOString(), '2026-12-10T09:00:00.000Z');
});

test('the notice carries the number and the promises', () => {
  const n = complaintNotice('CMP-7F3K2Q');
  assert.equal(n.id, 'complaint-CMP-7F3K2Q');
  assert.equal(n.heading, 'Complaint CMP-7F3K2Q received');
  assert.match(n.text, new RegExp(`within ${RULES.complaints.replyWorkingDays} working day,`));
  assert.match(n.text, /resolve it within 14 days/);
  assert.match(n.text, /FCCPC/);
});

test('the staff case says when to reply and when to resolve', async () => {
  const db = new FakeDb();
  const filed = await fileComplaint(db.client(), 'tunde', { topic: 'FEE_OR_REFUND', text: 'I was charged twice for one deal.', dealCode: null }, new Date('2026-12-11T16:00:00Z'));
  assert.equal(filed.replyBy.toISOString(), '2026-12-14T16:00:00.000Z');
  assert.equal(filed.resolveBy.toISOString(), '2026-12-25T16:00:00.000Z');
  const c = db.rows('ExceptionCase')[0];
  assert.match(c.suggestedAction, /Reply by Mon 14 Dec/);
  assert.match(c.suggestedAction, /FCCPC/);
});

test('a complaint number goes by text and email even when those are switched off; other notices follow the choices', async () => {
  const user = { phoneNumber: '+2348031234567', isPhoneVerified: true, email: 't@example.com', isEmailVerified: true, notificationPreferences: { push: true, email: false, sms: false, whatsapp: false } };
  const sentTo = async (activity: any) => {
    const sent: string[] = [];
    await dispatchNotifications(activity, user, { available: { push: true, email: true, sms: true, whatsapp: true }, claim: async () => true, sent: async () => {}, send: async c => { sent.push(c); } });
    return sent;
  };
  assert.equal(mustReachEverywhere({ id: 'complaint-CMP-1' }), true);
  assert.deepEqual(await sentTo({ id: 'complaint-CMP-1' }), ['email', 'sms']);
  assert.deepEqual(await sentTo({ id: 'other' }), []);
});

test('working days also skip Nigerian public holidays, moved off the weekend', async () => {
  const { nigerianHolidays, easterSunday } = await import('../functions/shared/ng-holidays');
  assert.equal(easterSunday(2027).toISOString().slice(0, 10), '2027-03-28');
  const off = nigerianHolidays(2026);
  // Christmas Friday 25 Dec; Boxing Day falls on Saturday and is taken on Monday 28 Dec.
  assert.ok(off.has('2026-12-25') && off.has('2026-12-28') && !off.has('2026-12-26'));
  assert.ok(nigerianHolidays(2027).has('2027-03-26') && nigerianHolidays(2027).has('2027-03-29'), 'Good Friday and Easter Monday');
  // A complaint on Thursday 24 Dec 2026 at noon: Friday is Christmas and Monday is Boxing Day, so Tuesday 29 Dec.
  assert.equal(addWorkingDays(new Date('2026-12-24T11:00:00Z'), 1).toISOString(), '2026-12-29T11:00:00.000Z');
  // New Year's Day 2027 is a Friday: a complaint on Thursday 31 Dec is answered by Monday 4 Jan.
  assert.equal(addWorkingDays(new Date('2026-12-31T11:00:00Z'), 1).toISOString(), '2027-01-04T11:00:00.000Z');
});
