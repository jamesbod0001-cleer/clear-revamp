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
