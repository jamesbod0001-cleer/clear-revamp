import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { v6Action } from '../functions/growth-action/v6-actions';
import { notificationPreferences, pushContent, pushDetailsHidden } from '../functions/shared/notification-preferences';
import { dispatchNotifications } from '../functions/shared/notification-dispatch';

test('preferences persist and unverified email cannot be enabled', async () => {
  const db = new FakeDb();
  const me = db.seed('User', { id: 'me' });
  const result: any = await v6Action(db.client(), me, 'me', 'notificationSet', { channel: 'push', enabled: false });
  assert.equal(result.preferences.push, false);
  assert.equal(notificationPreferences(db.table('User').get('me')!.notificationPreferences).push, false);
  await assert.rejects(v6Action(db.client(), me, 'me', 'notificationSet', { channel: 'push', enabled: 'yes' }), /INVALID_PREFERENCE/);
  const previous = process.env.NOTIFICATION_FROM_EMAIL;
  process.env.NOTIFICATION_FROM_EMAIL = 'notifications@example.com';
  try { await assert.rejects(v6Action(db.client(), me, 'me', 'notificationSet', { channel: 'email', enabled: true }), /VERIFY_EMAIL/); }
  finally { if (previous === undefined) delete process.env.NOTIFICATION_FROM_EMAIL; else process.env.NOTIFICATION_FROM_EMAIL = previous; }
});
test('opt-outs affect dispatch, unverified email is skipped, and each channel is claimed once', async () => {
  const claimed = new Set<string>(), sent: string[] = [];
  const deps = { available: { push: true, email: true, sms: true }, claim: async (id: string) => { if (claimed.has(id)) return false; claimed.add(id); return true; }, sent: async () => {}, send: async (ch: string) => { sent.push(ch); } };
  const activity = { id: 'a' };
  const user = { deviceToken: 'token', phoneNumber: '+234', email: 'me@example.com', isEmailVerified: false, notificationPreferences: { push: false, email: true, sms: true } };
  await dispatchNotifications(activity, user, deps);
  await dispatchNotifications(activity, user, deps);
  assert.deepEqual(sent, ['sms']);
});
test('ambiguous sends stay claimed and are not duplicated on a stream retry', async () => {
  const claimed = new Set<string>(); let calls = 0;
  const deps = { available: { push: true, email: false, sms: false }, claim: async (id: string) => { if (claimed.has(id)) return false; claimed.add(id); return true; }, sent: async () => {}, send: async () => { calls++; throw new Error('timeout'); } };
  const user = { deviceToken: 'token' };
  await assert.rejects(dispatchNotifications({ id: 'a' }, user, deps), /timeout/);
  await dispatchNotifications({ id: 'a' }, user, deps);
  assert.equal(calls, 1);
});

test('concurrent preference edits use a version check instead of overwriting another channel', async () => {
  const db = new FakeDb(); const original = db.seed('User', { id: 'me' });
  await v6Action(db.client(), original, 'me', 'notificationSet', { channel: 'push', enabled: false });
  await assert.rejects(v6Action(db.client(), original, 'me', 'notificationSet', { channel: 'sms', enabled: false }), /CHANGED/);
  const latest = db.table('User').get('me')!;
  await v6Action(db.client(), latest, 'me', 'notificationSet', { channel: 'sms', enabled: false });
  assert.equal(db.table('User').get('me')!.notificationPreferencesVersion, 2);
  assert.equal(notificationPreferences(db.table('User').get('me')!.notificationPreferences).push, false);
});

test('hide notification details is saved beside the channel switches and neither overwrites the other', async () => {
  const db = new FakeDb(); db.seed('User', { id: 'me' });
  const row = () => db.table('User').get('me')!;
  assert.equal(((await v6Action(db.client(), row(), 'me', 'notificationGet', {})) as any).hideDetails, false);
  assert.deepEqual(await v6Action(db.client(), row(), 'me', 'notificationPrivacySet', { hidden: true }), { hideDetails: true });
  assert.equal(pushDetailsHidden(row().notificationPreferences), true);
  // Turning a channel off afterwards keeps the privacy switch on.
  await v6Action(db.client(), row(), 'me', 'notificationSet', { channel: 'sms', enabled: false });
  assert.equal(pushDetailsHidden(row().notificationPreferences), true);
  assert.equal(notificationPreferences(row().notificationPreferences).sms, false);
  assert.equal(((await v6Action(db.client(), row(), 'me', 'notificationGet', {})) as any).hideDetails, true);
  // Turning it off again keeps the channel choice.
  await v6Action(db.client(), row(), 'me', 'notificationPrivacySet', { hidden: false });
  assert.equal(pushDetailsHidden(row().notificationPreferences), false);
  assert.equal(notificationPreferences(row().notificationPreferences).sms, false);
  await assert.rejects(v6Action(db.client(), row(), 'me', 'notificationPrivacySet', { hidden: 'yes' }), /INVALID_PREFERENCE/);
  // A stale copy of the settings cannot overwrite a newer one.
  const stale = { ...row() };
  await v6Action(db.client(), row(), 'me', 'notificationPrivacySet', { hidden: true });
  await assert.rejects(v6Action(db.client(), stale, 'me', 'notificationPrivacySet', { hidden: false }), /CHANGED/);
});

test('a push with details hidden says only that there is an update', () => {
  const activity = { heading: 'Payment received', supportingText: 'Adaeze paid ₦48,000 for iPhone 12', formattedAmount: '₦48,000', description: 'iPhone 12' };
  assert.deepEqual(pushContent(activity, false), { title: 'Cleer', body: 'Payment received. Adaeze paid ₦48,000 for iPhone 12', formattedAmount: '₦48,000', description: 'iPhone 12' });
  const hidden = pushContent(activity, true);
  assert.deepEqual(hidden, { title: 'Cleer', body: 'You have an update', formattedAmount: '', description: '' });
  assert.doesNotMatch(JSON.stringify(hidden), /Adaeze|48,000|iPhone/);
  assert.equal(pushDetailsHidden(undefined), false);
  assert.equal(pushDetailsHidden('{"hideDetails":true}'), true);
  assert.equal(pushDetailsHidden('not json'), false);
  assert.equal(pushDetailsHidden({ hideDetails: 'true' }), false);
});
