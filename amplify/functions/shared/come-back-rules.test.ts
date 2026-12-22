import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { RULES, inQuietHours, suggestionMaySend } from './rules';
import { notificationPreferences, reminderPreferences } from './notification-preferences';
import { v6Action } from '../growth-action/v6-actions';

const lagos = (h: number) => Date.parse(`2026-12-08T${String((h + 23) % 24).padStart(2, '0')}:30:00Z`);

test('Back-3-Reminders: quiet hours are 9 PM to 7 AM Lagos time, and at most one suggestion a day', () => {
  assert.equal(inQuietHours(lagos(20)), false);
  assert.equal(inQuietHours(lagos(21)), true);
  assert.equal(inQuietHours(lagos(2)), true);
  assert.equal(inQuietHours(lagos(7)), false);
  const at = (h: number, o: Partial<{ suggestions: boolean; quietHours: boolean; sentToday: number }> = {}) =>
    suggestionMaySend({ nowMs: lagos(h), suggestions: true, quietHours: true, sentToday: 0, ...o });
  assert.equal(at(10), true);
  assert.equal(at(22), false);
  assert.equal(at(22, { quietHours: false }), true);
  assert.equal(at(10, { sentToday: 1 }), false);
  assert.equal(at(10, { suggestions: false }), false);
});

test('the app reads the same quiet hours and daily cap', () => {
  const dart = readFileSync('packages/cleer_core/lib/config/cleer_rules.dart', 'utf8');
  const num = (name: string) => Number(new RegExp(`${name} = (\\d+)`).exec(dart)?.[1]);
  assert.equal(num('quietFromHour'), RULES.comeBack.quietFromHour);
  assert.equal(num('quietToHour'), RULES.comeBack.quietToHour);
  assert.equal(num('suggestionsPerDay'), RULES.comeBack.suggestionsPerDay);
  assert.equal(num('lowStockAt'), RULES.comeBack.lowStockAt);
  assert.equal(num('buyAgainCandidates'), RULES.comeBack.buyAgainCandidates);
  assert.equal(num('buyAgainShown'), RULES.comeBack.buyAgainShown);
  assert.equal(num('payAgainShown'), RULES.comeBack.payAgainShown);
});

test('reminder switches are saved beside the channels without losing either', async () => {
  assert.deepEqual(reminderPreferences(null), { suggestions: true, quietHours: true });
  const saved: any[] = [];
  const client = { graphql: async (q: any) => { saved.push(q.variables.input); return {}; } };
  const me = { notificationPreferences: JSON.stringify({ push: true, email: false, sms: false, whatsapp: false }), notificationPreferencesVersion: 3 };
  const r: any = await v6Action(client, me, 'u1', 'reminderSet', { key: 'suggestions', enabled: false });
  assert.deepEqual(r.reminders, { suggestions: false, quietHours: true });
  const stored = JSON.parse(saved[0].notificationPreferences);
  assert.equal(stored.suggestions, false);
  assert.equal(stored.whatsapp, false);
  assert.equal(saved[0].notificationPreferencesVersion, 4);
  // Turning a channel off later keeps the reminder switch.
  await v6Action(client, { ...me, notificationPreferences: saved[0].notificationPreferences, notificationPreferencesVersion: 4 }, 'u1', 'notificationSet', { channel: 'push', enabled: false });
  const after = JSON.parse(saved[1].notificationPreferences);
  assert.equal(after.push, false);
  assert.equal(after.suggestions, false);
  assert.deepEqual(notificationPreferences(saved[1].notificationPreferences), { push: false, email: false, sms: false, whatsapp: false });
  await assert.rejects(v6Action(client, me, 'u1', 'reminderSet', { key: 'push', enabled: true }), /INVALID_PREFERENCE/);
  const got: any = await v6Action(client, { notificationPreferences: saved[1].notificationPreferences }, 'u1', 'notificationGet', {});
  assert.deepEqual(got.reminders, { suggestions: false, quietHours: true });
});
