import test from 'node:test';
import assert from 'node:assert/strict';
import { activeNotices, cleanNotice, noticeIsLive } from './service-notice';
import { RULES } from './rules';

const NOW = Date.parse('2026-12-11T10:00:00.000Z');
const good = { kind: 'PAYMENTS', title: 'Bank transfers are slow today', body: 'Transfers from some banks are arriving late. Your money is safe and will show as soon as the bank sends it.', hours: 6 };

test('a clear notice is accepted and always has an end', () => {
  const r = cleanNotice(good, NOW);
  assert.equal(r.ok, true);
  if (r.ok) { assert.equal(r.notice.startsAt, '2026-12-11T10:00:00.000Z'); assert.equal(r.notice.endsAt, '2026-12-11T16:00:00.000Z'); }
  const byDefault = cleanNotice({ ...good, hours: undefined }, NOW);
  assert.equal(byDefault.ok && Date.parse(byDefault.notice.endsAt) - NOW, RULES.serviceNotices.defaultHours * 3_600_000);
});

test('a notice cannot carry a link, a phone number or an account number', () => {
  for (const body of ['Pay again here: https://cleer-refunds.example', 'Visit www.cleer-help.ng to confirm your account today', 'Call 0803 123 4567 to get your money released', 'Send the fee to account 0123456789 at any bank']) {
    const r = cleanNotice({ ...good, body }, NOW);
    assert.equal(r.ok, false, body); assert.equal(!r.ok && r.code, 'UNSAFE_TEXT', body);
  }
  assert.equal(cleanNotice({ ...good, body: 'Payouts sent after 5 PM will arrive tomorrow morning, by 9 AM.' }, NOW).ok, true, 'ordinary times are fine');
});

test('too long, too short, an unknown subject or a stay beyond the limit is refused', () => {
  assert.equal((cleanNotice({ ...good, kind: 'PARTY' }, NOW) as any).code, 'INVALID_KIND');
  assert.equal((cleanNotice({ ...good, title: 'x' }, NOW) as any).code, 'INVALID_TITLE');
  assert.equal((cleanNotice({ ...good, title: 'x'.repeat(RULES.serviceNotices.titleMax + 1) }, NOW) as any).code, 'INVALID_TITLE');
  assert.equal((cleanNotice({ ...good, body: 'short' }, NOW) as any).code, 'INVALID_BODY');
  assert.equal((cleanNotice({ ...good, hours: RULES.serviceNotices.maxHours + 1 }, NOW) as any).code, 'INVALID_HOURS');
  assert.equal((cleanNotice({ ...good, hours: 0 }, NOW) as any).code, 'INVALID_HOURS');
});

test('customers see only live notices, newest first, and never more than the limit', () => {
  const at = (h: number) => new Date(NOW + h * 3_600_000).toISOString();
  const rows = [
    { id: 'over', kind: 'PAYMENTS', title: 'Old', body: 'b', startsAt: at(-10), endsAt: at(-4) },
    { id: 'ended-by-team', kind: 'PAYOUTS', title: 'Ended', body: 'b', startsAt: at(-2), endsAt: at(4), endedAt: at(-1) },
    { id: 'live-older', kind: 'DELIVERY', title: 'Couriers', body: 'b', startsAt: at(-3), endsAt: at(3), createdById: 'staff-1' },
    { id: 'live-newer', kind: 'PAYMENTS', title: 'Banks', body: 'b', startsAt: at(-1), endsAt: at(5), createdById: 'staff-2' },
    { id: 'live-oldest', kind: 'CODES', title: 'Codes', body: 'b', startsAt: at(-5), endsAt: at(1) },
  ];
  const shown = activeNotices(rows, NOW);
  assert.deepEqual(shown.map(n => n.id), ['live-newer', 'live-older'].slice(0, RULES.serviceNotices.shownAtOnce));
  assert.equal('createdById' in shown[0], false, 'who posted it is not sent to customers');
  assert.equal(noticeIsLive(rows[0], NOW), false); assert.equal(noticeIsLive(rows[1], NOW), false); assert.equal(noticeIsLive(rows[3], NOW), true);
});

test('every ready-made notice in the staff console passes the same checks', async () => {
  const { readFileSync } = await import('node:fs');
  const arb = JSON.parse(readFileSync(new URL('../../../apps/cleer_admin/lib/l10n/app_en.arb', import.meta.url), 'utf8'));
  const presets = Object.keys(arb).filter(k => /^snPreset\w+Title$/.test(k));
  assert.equal(presets.length, 4);
  for (const k of presets) {
    const r = cleanNotice({ kind: 'GENERAL', title: arb[k], body: arb[k.replace(/Title$/, 'Body')], hours: 6 }, NOW);
    assert.equal(r.ok, true, `${k}: ${!r.ok && r.message}`);
  }
});
