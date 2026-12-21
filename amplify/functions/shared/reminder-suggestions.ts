import { reminderPreferences } from './notification-preferences';
import { listAll } from './list-all';
import { reorderInfo } from './reorder';

/**
 * Back-3-Reminders, "Dates you might want": from a buyer's own finished shop orders, the ones they may want again soon.
 *
 *  - repeat: the same seller and kind of thing bought at least REPEAT_MIN times, at a fairly steady gap (every gap within
 *    half the median of the others). Shown when the next visit is due within REPEAT_AHEAD_DAYS, or is late by less than
 *    one usual gap (later than that, the habit has probably stopped).
 *  - anniversary: an order released 11 to 13 months ago that was not repeated since. Shown in the ANNIVERSARY_AHEAD_DAYS
 *    before the day a year on, and on the day itself.
 *
 * Only shop orders count, because a tap reorders the same listing (shared/reorder.ts). There is no birthday or occasion
 * on a deal, so the dates come only from when things were bought. At most SHOWN come back, soonest first.
 */
const DAY = 86_400_000;
const WEEK = 7 * DAY;
export const SUGGEST = { REPEAT_MIN: 3, REPEAT_RECENT: 6, REPEAT_AHEAD_DAYS: 7, REGULAR_SPREAD: 0.5, MIN_GAP_DAYS: 7,
  ANNIVERSARY_FROM_MONTHS: 11, ANNIVERSARY_TO_MONTHS: 13, ANNIVERSARY_AHEAD_DAYS: 14, SHOWN: 3 } as const;

export type SuggestionDeal = { id?: string | null; senderId?: string | null; recipientId?: string | null; status?: string | null;
  releasedAt?: string | null; category?: string | null; description?: string | null; storefrontListingId?: string | null };
export type Suggestion = { kind: 'repeat' | 'anniversary'; agreementId: string; sellerId: string; category: string; title: string;
  lastAt: string; nextAt: string; everyWeeks: number | null };

const median = (xs: number[]) => { const s = [...xs].sort((a, b) => a - b); const m = s.length >> 1; return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2; };
const monthsBefore = (ms: number, months: number) => { const d = new Date(ms); d.setUTCMonth(d.getUTCMonth() - months); return d.getTime(); };
const yearAfter = (ms: number) => { const d = new Date(ms); d.setUTCFullYear(d.getUTCFullYear() + 1); return d.getTime(); };

/** The suggestions for [buyerId] from their deals. Deals they did not buy, unfinished deals and non-shop deals are ignored. */
export function reminderSuggestions(deals: SuggestionDeal[], buyerId: string, nowMs: number): Suggestion[] {
  const groups = new Map<string, { at: number; deal: SuggestionDeal }[]>();
  for (const d of deals) {
    const at = Date.parse(d?.releasedAt ?? '');
    if (!d?.id || d.senderId !== buyerId || d.status !== 'RELEASED' || !d.recipientId || typeof d.storefrontListingId !== 'string' || !Number.isFinite(at) || at > nowMs) continue;
    const key = `${d.recipientId}|${d.category ?? ''}`;
    groups.set(key, [...(groups.get(key) ?? []), { at, deal: d }]);
  }
  const out: Suggestion[] = [];
  for (const visits of groups.values()) {
    visits.sort((a, b) => a.at - b.at);
    const last = visits[visits.length - 1];
    const base = { agreementId: last.deal.id!, sellerId: last.deal.recipientId!, category: last.deal.category ?? '', title: last.deal.description ?? '', lastAt: new Date(last.at).toISOString() };
    // Orders a day or less apart are one visit (two items bought together, or a second payment for the same thing).
    const times: number[] = [];
    for (const v of visits) if (!times.length || v.at - times[times.length - 1] > DAY) times.push(v.at);
    if (times.length >= SUGGEST.REPEAT_MIN) {
      const recent = times.slice(-SUGGEST.REPEAT_RECENT);
      const gaps = recent.slice(1).map((t, i) => t - recent[i]);
      const gap = median(gaps);
      const regular = gap >= SUGGEST.MIN_GAP_DAYS * DAY && gaps.every(g => Math.abs(g - gap) <= SUGGEST.REGULAR_SPREAD * gap);
      const next = times[times.length - 1] + gap;
      if (regular && next - nowMs <= SUGGEST.REPEAT_AHEAD_DAYS * DAY && nowMs - next < gap) {
        out.push({ kind: 'repeat', ...base, nextAt: new Date(next).toISOString(), everyWeeks: Math.max(1, Math.round(gap / WEEK)) });
        continue;
      }
    }
    // Only the newest order with this seller can be an anniversary: an older one was repeated since.
    const anniversary = yearAfter(last.at);
    if (last.at >= monthsBefore(nowMs, SUGGEST.ANNIVERSARY_TO_MONTHS) && last.at <= monthsBefore(nowMs, SUGGEST.ANNIVERSARY_FROM_MONTHS) &&
        anniversary - nowMs <= SUGGEST.ANNIVERSARY_AHEAD_DAYS * DAY && anniversary - nowMs > -DAY) {
      out.push({ kind: 'anniversary', ...base, nextAt: new Date(anniversary).toISOString(), everyWeeks: null });
    }
  }
  return out.sort((a, b) => Date.parse(a.nextAt) - Date.parse(b.nextAt)).slice(0, SUGGEST.SHOWN);
}

/**
 * growthAction reminderSuggestions: the caller's own suggestions, each with the shop and listing as they are today so a
 * tap can reorder. Nothing when the caller turned "Dates and suggestions" off. A suggestion whose listing is gone is
 * left out; one that is sold out stays (`available: false`), and the reorder screen points to other sellers.
 */
export async function reminderSuggestionsFor(client: any, me: any, sub: string, nowMs = Date.now()) {
  if (!reminderPreferences(me?.notificationPreferences).suggestions) return { on: false, items: [] };
  const deals = await listAll<SuggestionDeal>(nextToken => client.models.Agreement.agreementsByBuyerAndDate({ senderId: sub }, { sortDirection: 'DESC', limit: 200, nextToken }));
  const items: any[] = [];
  for (const s of reminderSuggestions(deals, sub, nowMs)) {
    let r: any;
    try { r = await reorderInfo(client, sub, { agreementId: s.agreementId }, nowMs); }
    catch (e: any) { if (e?.name === 'NOT_FOUND') continue; throw e; }
    if (!r?.reorderable) continue;
    items.push({ kind: s.kind, agreementId: s.agreementId, listingId: r.listingId, storeName: r.storeName, handle: r.handle,
      title: r.title || s.title, category: r.category, available: r.available, lastAt: s.lastAt, nextAt: s.nextAt, everyWeeks: s.everyWeeks });
  }
  return { on: true, items };
}
