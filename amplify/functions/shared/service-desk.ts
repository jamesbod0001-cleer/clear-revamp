// A service seller's day: bookings and made-to-order collections in a window, and money made, sent and still held.
// Read by the app's Today, Bookings and My money screens (growth-action serviceDay / serviceMoney).
import { listAll } from './list-all';
import { itemAmountOf, RULES } from './rules';

const LAGOS = 3_600_000;
const DAY = 86_400_000;
const PAID = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'RELEASED'];
const HELD = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE'];

/** Lagos midnight of the day `ms` falls in, as a UTC instant. */
export const lagosMidnight = (ms: number) => Math.floor((ms + LAGOS) / DAY) * DAY - LAGOS;
/** Lagos midnight of the Monday of the week `ms` falls in. */
export function lagosWeekStart(ms: number) {
  const day = lagosMidnight(ms);
  const weekday = (new Date(day + LAGOS).getUTCDay() + 6) % 7; // Monday 0 … Sunday 6
  return day - weekday * DAY;
}

const parseTerms = (raw: unknown): any => { if (raw == null) return null; try { return typeof raw === 'string' ? JSON.parse(raw) : raw; } catch { return null; } };

/** When a deal happens for the seller: a booking's start, or a made-to-order job's collection or ready time. */
export function dealTime(a: any): { at: string; kind: 'BOOKING' | 'ORDER' } | null {
  if (typeof a.bookingStartsAt === 'string' && Number.isFinite(Date.parse(a.bookingStartsAt))) return { at: a.bookingStartsAt, kind: 'BOOKING' };
  const t = parseTerms(a.orderTerms);
  const day = t?.kind === 'DEPOSIT' ? t.collectionDate : t?.readyDate ?? t?.eventDate;
  if (typeof day !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(day)) return null;
  const time = typeof t?.collectionTime === 'string' && /^\d{2}:\d{2}$/.test(t.collectionTime) ? t.collectionTime : '09:00';
  const at = Date.parse(`${day}T${time}:00+01:00`);
  return Number.isFinite(at) ? { at: new Date(at).toISOString(), kind: 'ORDER' } : null;
}

export type DeskRow = {
  id: string; code: string; at: string; kind: 'BOOKING' | 'ORDER'; item: string; customer: string | null; amount: number;
  paid: boolean; state: 'WAITING' | 'CONFIRMED' | 'REMINDED' | 'FINISHED' | 'DONE'; deposit: number | null; terms: string | null;
  /** A booking the customer agreed no-show terms for: the minutes to wait before claiming. Null when there are none. */
  noShowMinutes: number | null;
};

/** The seller's bookings and orders between `from` and `to`, soonest first. Cancelled ones are left out. */
export function deskRows(rows: any[], sellerId: string, from: number, to: number, names: Map<string, string | null>): DeskRow[] {
  const out: DeskRow[] = [];
  for (const a of rows) {
    if (a.recipientId !== sellerId || a.serviceKind || !a.id) continue;
    if (!['AWAITING_FUNDING', ...PAID].includes(a.status)) continue;
    const when = dealTime(a);
    if (!when) continue;
    const at = Date.parse(when.at);
    if (at < from || at >= to) continue;
    const paid = PAID.includes(a.status);
    const terms = parseTerms(a.orderTerms);
    const state: DeskRow['state'] = !paid ? 'WAITING' : a.status === 'RELEASED' ? 'DONE'
      : ['READY_FOR_RELEASE', 'PROCESSING_RELEASE'].includes(a.status) ? 'FINISHED' : a.bookingReminderStage ? 'REMINDED' : 'CONFIRMED';
    out.push({ id: a.id, code: a.shortCode, at: when.at, kind: when.kind, item: String(a.description ?? '').split('\n')[0].split(' · ')[0].slice(0, 80),
      customer: a.senderId ? names.get(a.senderId) ?? null : null, amount: itemAmountOf(a), paid, state,
      deposit: terms?.kind === 'DEPOSIT' && Number.isFinite(Number(terms.deposit)) ? Number(terms.deposit) : null, terms: terms?.kind ?? null,
      noShowMinutes: a.bookingNoShowPercent === RULES.orders.bookingNoShowPercent ? RULES.orders.bookingNoShowWaitMs / 60_000 : null });
  }
  return out.sort((x, y) => x.at.localeCompare(y.at));
}

/** The first name a seller may see for a customer. */
export const firstName = (u: any): string | null => {
  const n = String(u?.legalFirstName || u?.firstName || '').trim().split(' ')[0];
  return n && n !== 'Pending' ? n.slice(0, 40) : null;
};

export async function serviceDay(client: any, sellerId: string, p: { from?: unknown; to?: unknown }, nowMs = Date.now()) {
  const from = typeof p.from === 'string' && Number.isFinite(Date.parse(p.from)) ? Date.parse(p.from) : lagosMidnight(nowMs);
  const to = typeof p.to === 'string' && Number.isFinite(Date.parse(p.to)) ? Date.parse(p.to) : from + DAY;
  // At most two months at a time, and never further back than a year.
  if (to <= from || to - from > 62 * DAY || from < nowMs - 366 * DAY) return { rows: [] };
  // Deals are found by when they were made: a booking or order is made before it happens, at most a year ahead.
  const since = new Date(Math.min(from, nowMs) - 366 * DAY).toISOString();
  const deals = await listAll<any>(nextToken => client.models.Agreement.agreementsBySellerAndDate(
    { recipientId: sellerId, createdAt: { ge: since } }, { nextToken }));
  const names = new Map<string, string | null>();
  for (const a of deals) {
    if (!a.senderId || names.has(a.senderId) || !dealTime(a)) continue;
    const { data: u } = await client.models.User.get({ id: a.senderId });
    names.set(a.senderId, firstName(u));
  }
  return { rows: deskRows(deals, sellerId, from, to, names) };
}

export type MoneyPayout = { amount: number; at: string; agreementId: string; customer: string | null };

/** Money made today and this week (sent to the seller's bank), by weekday, and what is still held for them. */
export function moneySummary(paid: MoneyPayout[], held: any[], nowMs: number) {
  const today = lagosMidnight(nowMs), week = lagosWeekStart(nowMs);
  const days = [0, 0, 0, 0, 0, 0, 0];
  let madeToday = 0, madeWeek = 0;
  const customers = new Set<string>();
  for (const p of paid) {
    const at = Date.parse(p.at);
    if (!Number.isFinite(at) || at < week || at > nowMs) continue;
    const kobo = Math.round(p.amount * 100);
    madeWeek += kobo;
    if (at >= today) madeToday += kobo;
    days[Math.min(6, Math.floor((at - week) / DAY))] += kobo;
    customers.add(p.customer ?? p.agreementId);
  }
  const heldRows = held.filter(a => HELD.includes(a.status) && !a.serviceKind);
  return {
    madeToday: madeToday / 100, madeWeek: madeWeek / 100, customersWeek: customers.size, days: days.map(d => d / 100),
    held: Math.round(heldRows.reduce((s, a) => s + itemAmountOf(a) * 100, 0)) / 100, heldCount: heldRows.length,
    weekStart: new Date(week).toISOString(),
  };
}

export async function serviceMoney(client: any, sellerId: string, nowMs = Date.now()) {
  const week = new Date(lagosWeekStart(nowMs)).toISOString();
  const payouts = await listAll<any>(nextToken => client.models.Payout.list({ filter: {
    participants: { contains: sellerId }, status: { eq: 'SUCCESSFUL' }, currency: { eq: 'NGN' }, createdAt: { ge: new Date(Date.parse(week) - 7 * DAY).toISOString() },
  }, nextToken }));
  const deals = new Map<string, any>();
  const paid: MoneyPayout[] = [];
  let last: { amount: number; at: string; bankName: string | null; last4: string | null } | null = null;
  for (const p of payouts) {
    const at = p.settledAt ?? p.createdAt;
    if (typeof at !== 'string' || at < week) continue;
    if (!deals.has(p.agreementId)) deals.set(p.agreementId, (await client.models.Agreement.get({ id: p.agreementId })).data ?? null);
    const a = deals.get(p.agreementId);
    if (!a || a.serviceKind || (p.payeeId ?? a.recipientId) !== sellerId) continue;
    paid.push({ amount: Number(p.amount) || 0, at, agreementId: p.agreementId, customer: a.senderId ?? null });
    if (!last || at > last.at) {
      const { data: dest } = await client.models.PayoutDestination.get({ accountNumber: p.recipientAccountNumber, bankCode: p.recipientBankCode });
      last = { amount: Number(p.amount) || 0, at, bankName: dest?.bankName ?? null, last4: String(p.recipientAccountNumber ?? '').slice(-4) || null };
    }
  }
  const open = await listAll<any>(nextToken => client.models.Agreement.agreementsBySellerAndDate(
    { recipientId: sellerId, createdAt: { ge: new Date(nowMs - 180 * DAY).toISOString() } }, { filter: { status: { ne: 'RELEASED' } }, nextToken }));
  return { ...moneySummary(paid, open.filter(a => a.recipientId === sellerId), nowMs), lastPayout: last };
}
