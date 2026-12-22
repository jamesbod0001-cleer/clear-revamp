import { createHash } from 'node:crypto';
import { discoverableByPhone } from './contact-verification';
import { maskedPayeeName } from './collaborator-payouts';
import { withinRateLimit } from './rate-limit';
import { publicSeller } from './public-seller';
import { listAll } from './list-all';

/**
 * Scam shield checker: look up a phone number, bank account number or shop handle before paying or shipping.
 * Shows only what Cleer already shows a payer (a masked name, verification, completed deals) plus scam reports
 * from other users. Reports never show who made them.
 */
const fail = (code: string, msg?: string): never => { const e = new Error(msg ? `${code}|${msg}` : code); e.name = code; throw e; };
const DAY = 86_400_000;
export const SCAM = { reportWindowDays: 90, badAt: 3, checksPerHour: 30, checksPerIpHour: 10, reportsPerDay: 5, freshDays: 14 } as const;

export type Subject = { type: 'PHONE' | 'ACCOUNT' | 'HANDLE'; value: string; key: string };

/** A Cleer web host (the app's isCleerLink mirrors this). */
export const isCleerHost = (host: string) => {
  const h = host.toLowerCase();
  return h === 'cleerpayments.com' || h.endsWith('.cleerpayments.com');
};

/** The shop handle in a Cleer storefront link (cleerpayments.com/s/<handle>), or null for any other text or host. */
export function storefrontLinkHandle(input: unknown): string | null {
  const raw = String(input ?? '').trim();
  if (!raw || raw.length > 200 || !/\/s\//i.test(raw)) return null;
  let url: URL;
  try { url = new URL(/^[a-z][a-z0-9+.-]*:\/\//i.test(raw) ? raw : `https://${raw}`); } catch { return null; }
  if (url.username || url.password || !['https:', 'http:'].includes(url.protocol) || !isCleerHost(url.hostname)) return null;
  const m = /^\/s\/([a-z0-9][a-z0-9-]{1,28}[a-z0-9])\/?$/i.exec(url.pathname);
  return m ? m[1].toLowerCase() : null;
}

/** What the person typed, as a phone number, a 10-digit account number, a shop handle or a Cleer shop link. */
export function parseSubject(input: unknown): Subject | null {
  const raw = String(input ?? '').trim();
  const linked = storefrontLinkHandle(raw);
  if (linked) return { type: 'HANDLE', value: linked, key: `HANDLE:${linked}` };
  if (!raw || raw.length > 60) return null;
  const digits = raw.replace(/[\s().-]/g, '');
  const key = (type: Subject['type'], value: string): Subject => ({ type, value, key: `${type}:${value}` });
  if (/^\+?234[789]\d{9}$/.test(digits)) return key('PHONE', '+' + digits.replace(/^\+/, ''));
  if (/^0[789]\d{9}$/.test(digits)) return key('PHONE', '+234' + digits.slice(1));
  // An account number, even when a bank name follows it ("0123456789 · OPay").
  const account = /^(\d{10})(?:\D.*)?$/.exec(raw.replace(/[\s-]/g, ''));
  if (account) return key('ACCOUNT', account[1]);
  const handle = raw.replace(/^@/, '').toLowerCase();
  if (/^[a-z0-9][a-z0-9._-]{1,28}[a-z0-9]$/.test(handle)) return key('HANDLE', handle);
  return null;
}

async function storeFor(client: any, s: Subject) {
  if (s.type !== 'HANDLE') return null;
  const { data } = await client.models.Storefront.storefrontByHandle({ handle: s.value.replace(/[._]/g, '-') });
  return data?.[0] ?? null;
}

/**
 * Trust-Verify: the live Cleer shop a handle or link names, as its public page shows it (name, trust score, ID
 * and business checks). Null when there is no such shop, it isn't live, or its owner can't take orders.
 */
export function sellerMatch(store: any, user: any) {
  if (!store || store.status !== 'LIVE' || !user) return null;
  const p = publicSeller(user);
  if (!p?.active) return null;
  return { handle: store.handle, name: store.name, trust: p.trust ?? null, verified: p.verified, business: p.level === 'BUSINESS' };
}

const reportId = (subjectKey: string, reporterId: string) => createHash('sha256').update(`${subjectKey}|${reporterId}`).digest('hex').slice(0, 40);

export async function subjectUser(client: any, s: Subject) {
  if (s.type === 'PHONE') {
    const { data } = await client.models.User.userByPhone({ phoneNumber: s.value });
    return (data ?? []).find(discoverableByPhone) ?? null;
  }
  if (s.type === 'HANDLE') {
    const store = await storeFor(client, s);
    return store ? (await client.models.User.get({ id: store.ownerId })).data ?? null : null;
  }
  const { data } = await client.models.PayoutDestination.list({ accountNumber: s.value, filter: { accountNumber: { eq: s.value } }, limit: 5 });
  const dest = (data ?? []).find((d: any) => d.accountNumber === s.value);
  return dest?.userId ? (await client.models.User.get({ id: dest.userId })).data ?? null : null;
}

export async function recentReports(client: any, subjectKey: string, now: number) {
  const since = new Date(now - SCAM.reportWindowDays * DAY).toISOString();
  const { data } = await client.models.ScamReport.reportsBySubject({ subjectKey }, { sortDirection: 'DESC', limit: 200 });
  const rows = (data ?? []).filter((r: any) => !r.removedAt && r.createdAt >= since);
  return { count: new Set(rows.map((r: any) => r.reporterId)).size, last: rows[0]?.createdAt ?? null };
}

const monthYear = (iso?: string | null) => iso ? new Date(iso).toLocaleDateString('en-NG', { month: 'short', year: 'numeric', timeZone: 'Africa/Lagos' }) : '—';
const dayMonthYear = (iso: string) => new Date(iso).toLocaleDateString('en-NG', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'Africa/Lagos' });

export async function scamCheck(client: any, who: { sub?: string; ip?: string | null }, q: unknown, now = Date.now(), limit = withinRateLimit) {
  const s = parseSubject(q);
  if (!s) fail('INVALID_QUERY', 'Enter a phone number, a 10-digit account number, a shop @handle or a Cleer shop link.');
  const allowed = who.sub ? await limit('scamCheck', who.sub, SCAM.checksPerHour, 3600) : !!who.ip && await limit('scamCheckIp', who.ip, SCAM.checksPerIpHour, 3600);
  if (!allowed) fail('TOO_MANY', 'Too many checks. Try again in an hour.');
  const [store, reports] = await Promise.all([storeFor(client, s!), recentReports(client, s!.key, now)]);
  const user = s!.type === 'HANDLE'
    ? (store ? (await client.models.User.get({ id: store.ownerId })).data ?? null : null)
    : await subjectUser(client, s!);
  const seller = sellerMatch(store, user);
  const restricted = !!user && ['FROZEN', 'CLOSED', 'SUSPENDED'].includes(user.accountStatus ?? '');
  const verified = !!user && (user.kycTier === 'NIN' || user.kycTier === 'BUSINESS');
  const completed = user?.completedCount ?? 0;
  const joinedDays = user?.createdAt ? (now - Date.parse(user.createdAt)) / DAY : null;
  const reportRow: [string, string] = ['Scam reports', reports.count ? `${reports.count} in the last ${SCAM.reportWindowDays} days` : '0'];
  const who_rows: [string, string][] = user ? [
    ['Name on Cleer', maskedPayeeName(user)],
    ['On Cleer since', monthYear(user.createdAt)],
    ['ID', verified ? 'Verified' : 'Not verified'],
    ['Completed', `${completed} transaction${completed === 1 ? '' : 's'}`],
  ] : [['On Cleer', 'No account found']];
  const rows = [...who_rows, reportRow, ...(reports.last ? [['Last reported', dayMonthYear(reports.last)] as [string, string]] : [])];

  if (restricted || reports.count >= SCAM.badAt) {
    return { kind: 'bad', title: restricted && !reports.count ? 'Restricted by Cleer' : `${reports.count} scam report${reports.count === 1 ? '' : 's'}`,
      body: 'Do not pay or ship to this person outside Cleer. If they send a Cleer link, check it in Verify a link first.',
      rows: [...rows, ...(restricted ? [['Cleer status', 'Restricted'] as [string, string]] : [])], subject: s!.type, seller };
  }
  if (reports.count > 0) {
    return { kind: 'fresh', title: `Reported ${reports.count} time${reports.count === 1 ? '' : 's'}`, body: 'Other users reported this. Be careful: pay only through Cleer and inspect before you release.', rows, subject: s!.type, seller };
  }
  if (!user) {
    return { kind: 'fresh', title: 'Not on Cleer · no history', body: 'We have no record of this. Ask them to send a Cleer link, so your money is held until you have what you paid for.', rows, subject: s!.type, seller };
  }
  if (!verified || completed === 0 || (joinedDays != null && joinedDays < SCAM.freshDays)) {
    return { kind: 'fresh', title: 'New, no history yet', body: `${verified ? 'ID verified, but' : 'ID not verified and'} ${completed === 0 ? 'no completed sales' : 'only a short history'}. Use escrow and inspect before you release.`, rows, subject: s!.type, seller };
  }
  return { kind: 'clean', title: 'No reports found', body: 'ID verified with completed deals on Cleer. Still pay only through Cleer.', rows, subject: s!.type, seller };
}

/** One report per person per subject. The reporter is never shown to anyone but Cleer staff. */
export async function addScamReport(client: any, sub: string, p: any, now = Date.now(), limit = withinRateLimit) {
  const s = parseSubject(p?.q);
  if (!s) fail('INVALID_QUERY', 'Enter a phone number, a 10-digit account number, a shop @handle or a Cleer shop link.');
  const note = String(p?.note ?? '').replace(/\s+/g, ' ').trim().slice(0, 300);
  const target = await subjectUser(client, s!);
  if (target?.id === sub) fail('SELF', 'You can’t report yourself.');
  const id = reportId(s!.key, sub);
  const existing = await client.models.ScamReport.get({ id });
  if (existing.data && !existing.data.removedAt) return { ok: true, already: true };
  if (!(await limit('scamReport', sub, SCAM.reportsPerDay, 86_400))) fail('TOO_MANY', 'You’ve sent several reports today. Contact support if you need to report more.');
  const row = { id, subjectKey: s!.key, subjectType: s!.type, reporterId: sub, reportedUserId: target?.id ?? null, note: note || null, createdAt: new Date(now).toISOString() };
  const saved = existing.data ? await client.models.ScamReport.update({ ...row, removedAt: null }) : await client.models.ScamReport.create(row);
  if (saved.errors?.length) fail('SAVE_FAILED', 'We couldn’t save your report. Try again.');
  return { ok: true, already: false };
}

/**
 * "Scams this week" on the free checker (/check): what people reported in the last 7 days, as counts only. Never
 * a reported number, account, handle, note or reporter: those stay with staff. Reports staff removed are left out.
 * `repeated` is how many numbers, accounts or shops had enough reports this week to show as reported ([SCAM.badAt]).
 */
export async function scamWeek(client: any, now = Date.now()) {
  const since = new Date(now - 7 * DAY).toISOString();
  const rows = await listAll<any>(nextToken => client.models.ScamReport.list({ filter: { createdAt: { ge: since } }, limit: 1000, nextToken }));
  const live = rows.filter(r => !r.removedAt && typeof r.createdAt === 'string' && r.createdAt >= since);
  const byType = { PHONE: 0, ACCOUNT: 0, HANDLE: 0 } as Record<'PHONE' | 'ACCOUNT' | 'HANDLE', number>;
  const perSubject = new Map<string, number>();
  for (const r of live) {
    if (r.subjectType in byType) byType[r.subjectType as keyof typeof byType]++;
    perSubject.set(r.subjectKey, (perSubject.get(r.subjectKey) ?? 0) + 1);
  }
  return { from: since, to: new Date(now).toISOString(), reports: live.length, byType, repeated: [...perSubject.values()].filter(n => n >= SCAM.badAt).length };
}
