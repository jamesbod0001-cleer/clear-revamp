import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { v6Action } from '../functions/growth-action/v6-actions';
import { notificationPreferences } from '../functions/shared/notification-preferences';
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
