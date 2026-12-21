import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// Alerts-Map and Back-4: the alerts that had no backend event. Each fires once (a fixed id, so a re-run or a retry
// never tells anyone twice), reminders wait out quiet hours, and every push is titled "Cleer" with no amount in it.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();

const { runReleaseReminders, remindStagesDueTomorrow } = await import('../functions/evaluate-deadlines/reminders');
const { sweepCancellations } = await import('../functions/shared/cancel');
const { flagFundingIssues } = await import('../functions/shared/collection-refresh');
const { handler: growth } = await import('../functions/growth-action/handler');
const nudges = await import('../functions/shared/deal-nudges');
const { dispatchNotifications } = await import('../functions/shared/notification-dispatch');
const { pushContent } = await import('../functions/shared/notification-preferences');
const { activityPushRoute } = await import('../functions/shared/agreement-activity');

const H = 3_600_000;
const client = () => db.client();
const activities = (userId: string, heading?: string) => db.rows('Activity').filter(r => r.userId === userId && (!heading || r.heading === heading));
const quietOff = JSON.stringify({ quietHours: false });

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'seller', firstName: 'Bimbo', accountStatus: 'ACTIVE' });
  db.seed('User', { id: 'buyer', firstName: 'Ngozi', lastName: 'Okafor', accountStatus: 'ACTIVE' });
});

/** What reaches the phone for one activity: the channels sent and the push itself. */
async function deliver(activity: any, user: any) {
  const sentOn: string[] = [];
  await dispatchNotifications(activity, user, {
    available: { push: true, sms: true }, claim: async () => true, sent: async () => undefined,
    send: async (channel) => { sentOn.push(channel); },
  });
  return { sentOn, push: pushContent(activity, false) };
}

/** Every new alert: titled "Cleer", no amount in the heading (it leads the lock-screen text), and opens the deal. */
function assertLockScreenSafe(activity: any, dealId: string) {
  const push = pushContent(activity, false);
  assert.equal(push.title, 'Cleer');
  assert.doesNotMatch(push.title, /₦|\d/);
  assert.doesNotMatch(activity.heading, /₦/, 'no amount in the heading');
  assert.equal(activityPushRoute(activity), `/agreements/details/${dealId}`, 'the tap opens the deal');
}

// ── The buyer hasn't confirmed yet ───────────────────────────────────────────────────────────────────────────────

const night = Date.parse('2026-12-20T22:30:00Z'); // 23:30 in Lagos: quiet hours
const morning = Date.parse('2026-12-21T06:30:00Z'); // 07:30 in Lagos

function silentDeal(extra: Record<string, unknown> = {}) {
  return db.seed('Agreement', {
    id: 'goods1', status: 'READY_FOR_RELEASE', category: 'physical_goods', senderId: 'buyer', recipientId: 'seller',
    participants: ['buyer', 'seller'], amount: 22_500, currency: 'NGN', description: 'Sofa set',
    inspectionWindowSec: 24 * 3600, releaseEligibleAt: new Date(night + 11 * H).toISOString(), ...extra,
  });
}

test('silent buyer: the seller hears once, after quiet hours, and the buyer still gets their own reminder', async () => {
  silentDeal();
  await runReleaseReminders(client(), night);
  assert.equal(activities('seller').length, 0, 'nothing to the seller at 23:30 Lagos time');
  assert.equal(activities('buyer').length, 1, 'the buyer’s deadline reminder is not a suggestion: it still goes');
  await runReleaseReminders(client(), morning);
  await runReleaseReminders(client(), morning + 5 * 60_000);
  const told = activities('seller', nudges.SILENT_BUYER_HEADING);
  assert.equal(told.length, 1, 'once only');
  assert.match(told[0].supportingText, /ends at 10:30, 21 Dec, Nigeria time/);
  assert.match(told[0].supportingText, /₦22,500/);
  assert.doesNotMatch(told[0].supportingText, /paid when|released to you/, 'no payment promise: weak proof is checked by staff first');
  assert.ok(db.table('Agreement').get('goods1')!.remindersSent.includes(nudges.SILENT_BUYER_KEY));
  assertLockScreenSafe(told[0], 'goods1');
});

test('silent buyer: no notice for a held deal, a service, or someone who turned quiet hours off gets it at night', async () => {
  silentDeal({ payoutHold: true });
  await runReleaseReminders(client(), night);
  silentDeal({ id: 'goods1', category: 'service' });
  await runReleaseReminders(client(), night + 60_000);
  assert.equal(activities('seller').length, 0);
  db.tables.get('Agreement')!.clear();
  db.seed('User', { id: 'seller', firstName: 'Bimbo', accountStatus: 'ACTIVE', notificationPreferences: quietOff });
  silentDeal();
  await runReleaseReminders(client(), night);
  assert.equal(activities('seller', nudges.SILENT_BUYER_HEADING).length, 1);
});

test('silent buyer: a seller with push turned off gets no push for it', async () => {
  db.seed('User', { id: 'seller', firstName: 'Bimbo', accountStatus: 'ACTIVE', deviceToken: 'tok', phoneNumber: '+2348000000000',
    notificationPreferences: JSON.stringify({ push: false, sms: true, quietHours: false }) });
  silentDeal();
  await runReleaseReminders(client(), night);
  const [activity] = activities('seller', nudges.SILENT_BUYER_HEADING);
  const { sentOn } = await deliver(activity, db.table('User').get('seller'));
  assert.deepEqual(sentOn, ['sms']);
});

// ── A buyer's order waiting for the seller ───────────────────────────────────────────────────────────────────────

test('order waiting: the seller is reminded once, 12 hours before an unaccepted order ends', async () => {
  db.seed('User', { id: 'seller', firstName: 'Bimbo', accountStatus: 'ACTIVE', notificationPreferences: quietOff });
  const acceptBy = Date.now() + 6 * H;
  db.seed('Agreement', { id: 'order1', status: 'AWAITING_RECIPIENT', initiatorRole: 'SENDER', initiatorId: 'buyer', senderId: 'buyer',
    recipientId: 'seller', participants: ['buyer', 'seller'], amount: 15_000, currency: 'NGN', description: 'Cake',
    acceptBy: new Date(acceptBy).toISOString(), createdAt: new Date(acceptBy - 72 * H).toISOString() });
  await sweepCancellations(client());
  await sweepCancellations(client());
  const told = activities('seller', nudges.ACCEPT_SOON_HEADING);
  assert.equal(told.length, 1);
  assert.match(told[0].supportingText, /^Ngozi is waiting for you to accept their ₦15,000 order\. Accept by .*Nigeria time, or the deal ends\.$/);
  assert.equal(db.table('Agreement').get('order1')!.status, 'AWAITING_RECIPIENT', 'a reminder changes nothing about the deal');
  assertLockScreenSafe(told[0], 'order1');
});

test('order waiting: not before the last 12 hours, not once accepted, not in quiet hours', () => {
  const a = { status: 'AWAITING_RECIPIENT', initiatorRole: 'SENDER', senderId: 'buyer', recipientId: 'seller' };
  const now = Date.now();
  assert.equal(nudges.acceptSoonDue(a, now + 13 * H, now), false);
  assert.equal(nudges.acceptSoonDue(a, now + 11 * H, now), true);
  assert.equal(nudges.acceptSoonDue({ ...a, acceptedAt: 'x' }, now + 11 * H, now), false, 'waited on for a delivery choice instead');
  assert.equal(nudges.acceptSoonDue({ ...a, remindersSent: [nudges.ACCEPT_SOON_KEY] }, now + 11 * H, now), false);
  assert.equal(nudges.acceptSoonDue({ ...a, recipientId: null }, now + 11 * H, now), false, 'nobody to remind yet');
  assert.equal(nudges.reminderMaySendNow({}, night), false);
  assert.equal(nudges.reminderMaySendNow({}, morning), true);
  assert.equal(nudges.reminderMaySendNow({ notificationPreferences: quietOff }, night), true);
  assert.equal(nudges.reminderMaySendNow({ accountStatus: 'FROZEN', notificationPreferences: quietOff }, morning), false);
});

// ── A stage due tomorrow ─────────────────────────────────────────────────────────────────────────────────────────

test('stage due: the seller is reminded the day before, once, with the stage’s own amount', async () => {
  const nine = Date.parse('2026-12-20T08:00:00Z'); // 09:00 Lagos, when the daily sweep runs
  db.seed('Agreement', { id: 'tailor1', status: 'IN_PROGRESS', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'],
    amount: 20_000, currency: 'NGN', description: 'Ngozi’s dress', disbursementType: 'MILESTONES' });
  const fitting = { id: 'm2', agreementId: 'tailor1', name: 'Fitting', amount: 8_000, status: 'IN_PROGRESS', expectedReleaseDate: '2026-12-21' };
  const later = { id: 'm3', agreementId: 'tailor1', name: 'Final', amount: 12_000, status: 'IN_PROGRESS', expectedReleaseDate: '2026-12-28' };
  await remindStagesDueTomorrow(client(), [fitting, later], nine);
  await remindStagesDueTomorrow(client(), [fitting, later], nine + 60_000);
  const told = activities('seller', nudges.STAGE_SOON_HEADING);
  assert.equal(told.length, 1);
  assert.equal(told[0].supportingText, '“Fitting” is due tomorrow. Mark it done in Cleer when it’s finished, so Ngozi can approve the ₦8,000 for it.');
  assertLockScreenSafe(told[0], 'tailor1');
  db.seed('Agreement', { ...db.table('Agreement').get('tailor1'), activeDisputeId: 'd1' });
  await remindStagesDueTomorrow(client(), [{ ...fitting, id: 'm4' }], nine);
  assert.equal(activities('seller', nudges.STAGE_SOON_HEADING).length, 1, 'not while the deal is disputed');
  assert.equal(nudges.lagosTomorrow(Date.parse('2026-12-20T23:30:00Z')), '2026-12-22', 'after 23:00 UTC it is already the 21st in Lagos');
});

// ── A payment held for a name check ──────────────────────────────────────────────────────────────────────────────

test('name check: the seller is told the money is held, once, without the payer’s name, and how the check ended', async () => {
  const deal = db.seed('Agreement', { id: 'agree1', status: 'FUNDED', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'],
    amount: 45_000, currency: 'NGN', description: 'Phone', initiatorRole: 'SENDER', initiatorId: 'buyer' });
  const charge = { id: 'c11', amount: 46_000, currency: 'NGN', meta: { originatorname: 'CHIOMA ADEYEMI' } };
  await flagFundingIssues(client(), deal, charge, 46_000);
  await flagFundingIssues(client(), db.table('Agreement').get('agree1'), charge, 46_000);
  const held = activities('seller', nudges.NAME_CHECK_SELLER_HEADING);
  assert.equal(held.length, 1);
  assert.doesNotMatch(JSON.stringify(held[0]), /CHIOMA|ADEYEMI/i, 'the seller never sees the payer’s name');
  assert.match(held[0].supportingText, /₦46,000 is in and held/);
  assertLockScreenSafe(held[0], 'agree1');
  assert.equal(db.table('Agreement').get('agree1')!.payoutHold, true);

  const answer = (a: string) => Promise.resolve(growth({ identity: { sub: 'buyer' }, arguments: { action: 'answerPayerName', payload: JSON.stringify({ agreementId: 'agree1', answer: a }) } } as any, {} as any, () => {}));
  await answer('FAMILY');
  const done = activities('seller', 'Payment check done');
  assert.equal(done.length, 1);
  assert.equal(db.table('Agreement').get('agree1')!.payoutHold, false);
  await answer('FAMILY').catch(() => undefined); // already answered: refused, and nothing new is said
  assert.equal(activities('seller', 'Payment check done').length, 1);
  assertLockScreenSafe(done[0], 'agree1');
});

test('name check: an unknown sender tells the seller not to send the item', async () => {
  db.seed('Agreement', { id: 'agree2', status: 'FUNDED', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'],
    amount: 45_000, currency: 'NGN', description: 'Phone', initiatorRole: 'SENDER', initiatorId: 'buyer' });
  await flagFundingIssues(client(), db.table('Agreement').get('agree2'), { id: 'c12', amount: 46_000, currency: 'NGN', meta: { originatorname: 'CHIOMA ADEYEMI' } }, 46_000);
  await Promise.resolve(growth({ identity: { sub: 'buyer' }, arguments: { action: 'answerPayerName', payload: JSON.stringify({ agreementId: 'agree2', answer: 'UNKNOWN' }) } } as any, {} as any, () => {}));
  const [back] = activities('seller', 'Payment going back to the sender');
  assert.match(back.supportingText, /Don’t send the item/);
  assert.equal(db.table('Agreement').get('agree2')!.payoutHold, true, 'the hold stays: staff refund it');
});
