import { RULES } from './rules';

/**
 * A short notice the team posts for every customer when something outside Cleer is slowing things down: a bank's
 * transfers are delayed, payouts are slow because the banks' network is down, codes by SMS are arriving late,
 * couriers are not moving. People panic when a transfer does not show, so the app tells them at once that their money
 * is safe and what to expect, instead of each of them writing to support.
 *
 * A notice always ends by itself (RULES.serviceNotices.maxHours at most), so a forgotten one never stays up.
 */
export const NOTICE_KINDS = ['PAYMENTS', 'PAYOUTS', 'CODES', 'DELIVERY', 'GENERAL'] as const;
export type NoticeKind = typeof NOTICE_KINDS[number];
export type Notice = { id?: string; kind: NoticeKind; title: string; body: string; startsAt: string; endsAt: string; endedAt?: string | null };

export type Cleaned = { ok: true; notice: Omit<Notice, 'id'> } | { ok: false; code: string; message: string };

const tidy = (v: unknown) => String(v ?? '').replace(/\s+/g, ' ').trim();
/** A link, or a long run of digits (a phone or account number). A notice never asks anyone to go anywhere or pay anyone. */
const UNSAFE = /https?:|www\.|\.(com|ng|net|org|io|co)\b|\d[\d\s-]{6,}\d/i;

/** Checks what a staff member typed and turns it into a notice, or says plainly what is wrong with it. */
export function cleanNotice(p: any, nowMs = Date.now()): Cleaned {
  const R = RULES.serviceNotices;
  const kind = String(p?.kind ?? 'GENERAL').toUpperCase() as NoticeKind;
  if (!NOTICE_KINDS.includes(kind)) return { ok: false, code: 'INVALID_KIND', message: 'Choose what the notice is about.' };
  const title = tidy(p?.title), body = tidy(p?.body);
  if (title.length < 4 || title.length > R.titleMax) return { ok: false, code: 'INVALID_TITLE', message: `Write a heading of up to ${R.titleMax} characters.` };
  if (body.length < 10 || body.length > R.bodyMax) return { ok: false, code: 'INVALID_BODY', message: `Write a message of up to ${R.bodyMax} characters.` };
  if (UNSAFE.test(title) || UNSAFE.test(body)) return { ok: false, code: 'UNSAFE_TEXT', message: 'A notice cannot contain a link, a phone number or an account number.' };
  const hours = Number(p?.hours ?? R.defaultHours);
  if (!Number.isFinite(hours) || hours < 1 || hours > R.maxHours) return { ok: false, code: 'INVALID_HOURS', message: `Choose how long it stays up: 1 to ${R.maxHours} hours.` };
  return { ok: true, notice: { kind, title, body, startsAt: new Date(nowMs).toISOString(), endsAt: new Date(nowMs + Math.round(hours) * 3_600_000).toISOString() } };
}

/** Whether a notice is showing at this moment: started, not ended by the team, and not past its own end. */
export const noticeIsLive = (n: { startsAt?: string | null; endsAt?: string | null; endedAt?: string | null }, nowMs = Date.now()) =>
  !n.endedAt && Date.parse(n.startsAt ?? '') <= nowMs && nowMs < Date.parse(n.endsAt ?? '');

/** What customers are shown now: the newest live notices, at most RULES.serviceNotices.shownAtOnce, with nothing internal. */
export function activeNotices(rows: any[], nowMs = Date.now()) {
  return rows.filter(n => noticeIsLive(n, nowMs))
    .sort((a, b) => String(b.startsAt).localeCompare(String(a.startsAt)))
    .slice(0, RULES.serviceNotices.shownAtOnce)
    .map(n => ({ id: n.id, kind: n.kind, title: n.title, body: n.body, endsAt: n.endsAt }));
}
