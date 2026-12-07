import type { CourierCapabilities, Quote } from './providers/courier-provider';
import { toKobo, fromKobo } from './money';

export type DeliveryClass = 'standard' | 'same_day';
export type QuoteSort = 'price' | 'speed' | 'best';
export const SAME_DAY_MAX_HOURS = 8;
/** Used when a courier's written cover is not on record. Operators can raise it per partner or globally. */
export const DEFAULT_UNKNOWN_CAP_NGN = 100_000;

/** The common quote card (decision 25 Nov 2026): every adapter's answer is shown in this one shape. */
export interface RoutedQuote extends Quote {
  /** Courier price + Cleer markup (0 at launch) + any cover that applies. This is what the user pays for delivery. */
  totalNgn: number;
  markupNgn: number;
  /** Cover included in the courier price; null when the courier has not confirmed a figure. */
  includedCoverNgn: number | null;
  /** Cover added to this quote: required (value above included cover, locked on) or chosen with the tick-box. */
  coverNgn: number;
  coverRequired: boolean;
  /** Price of optional cover below the included limit, when the courier sells it; null when not offered. */
  optionalCoverNgn: number | null;
  proofOfDelivery: 'PHOTO' | 'PHOTO_AND_OTP' | 'SIGNATURE' | 'VARIES' | 'UNKNOWN';
  supportsHandoverCode: boolean;
  /** Without code support the courier's own proof plus buyer confirmation completes the delivery. */
  proofMode: 'HANDOVER_CODE' | 'COURIER_POD_AND_BUYER';
  sameDay: boolean;
  tags: Array<'cheapest' | 'fastest' | 'recommended'>;
  /** Kept for existing app builds: same value as includedCoverNgn. */
  liabilityCapNgn: number | null;
}
export interface RouterInput {
  quotes: Quote[];
  capabilities: (provider: string) => CourierCapabilities | undefined;
  valueNgn: number;
  deliveryClass: DeliveryClass;
  /** The buyer ticked optional cover (below the included limit). */
  optionalCover?: boolean;
  markupNgn?: number;
  sort?: QuoteSort;
  unknownCapNgn?: number;
}
export interface RouterResult { quotes: RoutedQuote[]; hidden: { liability: number; sameDay: number } }

/** Perishable items arrive the same day; everything else is standard. */
export const deliveryClassOf = (a: { isPerishable?: boolean | null }): DeliveryClass => a.isPerishable ? 'same_day' : 'standard';
export const parseSort = (v: unknown): QuoteSort => v === 'speed' || v === 'best' ? v : 'price';

const positiveEnv = (v: string | undefined, fallback: number) => { const n = Number(v); return Number.isFinite(n) && n > 0 ? n : fallback; };
export const unknownCapFrom = (source: NodeJS.ProcessEnv = process.env) => positiveEnv(source.COURIER_UNKNOWN_CAP_NGN, DEFAULT_UNKNOWN_CAP_NGN);
/** Decision 25 Nov: no Cleer markup at launch. Kept configurable so a booking fee can be added later. */
export function deliveryMarkupFrom(source: NodeJS.ProcessEnv = process.env) {
  const n = Number(source.DELIVERY_FEE_MARKUP_NGN ?? 0);
  return Number.isFinite(n) && n >= 0 ? fromKobo(toKobo(n)) : 0;
}

/** Cheapest cover option that reaches the value, rounded up to the kobo. null when none can cover it. */
export function coverCost(options: CourierCapabilities['coverOptions'], valueNgn: number): number | null {
  const costs = (options ?? []).filter(o => o.maxNgn >= valueNgn)
    .map(o => o.flatNgn ?? (o.rate !== undefined ? Math.ceil(o.rate * valueNgn * 100) / 100 : NaN))
    .filter(c => Number.isFinite(c) && c >= 0);
  return costs.length ? Math.min(...costs) : null;
}

/**
 * Filters then prices then ranks.
 * - Same-day deals only see couriers that can deliver within hours.
 * - Above the courier's included cover, cover is added and locked on; a courier that cannot cover the value is hidden.
 * - Below it, cover is an optional tick-box where the courier sells it.
 * - Cheapest first (by what the user pays), with tags for cheapest, fastest and recommended.
 */
export function routeQuotes(input: RouterInput): RouterResult {
  const unknownCap = input.unknownCapNgn ?? DEFAULT_UNKNOWN_CAP_NGN;
  const markupNgn = input.markupNgn ?? 0;
  const hidden = { liability: 0, sameDay: 0 };
  const kept: RoutedQuote[] = [];
  for (const q of input.quotes) {
    const caps = input.capabilities(q.provider) ?? {};
    if (input.deliveryClass === 'same_day' && !(caps.sameDay && q.etaHours !== undefined && q.etaHours <= SAME_DAY_MAX_HOURS)) { hidden.sameDay++; continue; }
    const included = caps.liabilityCapNgn ?? unknownCap;
    const extra = coverCost(caps.coverOptions, input.valueNgn);
    let coverNgn = 0, coverRequired = false, optionalCoverNgn: number | null = null;
    if (input.valueNgn > included) {
      if (extra === null) { hidden.liability++; continue; }
      coverNgn = extra; coverRequired = true;
    } else {
      optionalCoverNgn = extra;
      if (input.optionalCover && extra !== null) coverNgn = extra;
    }
    const supportsHandoverCode = caps.handoverCode === true;
    const totalNgn = fromKobo(toKobo(q.price) + toKobo(markupNgn) + toKobo(coverNgn));
    kept.push({ ...q, totalNgn, markupNgn, includedCoverNgn: caps.liabilityCapNgn ?? null, liabilityCapNgn: caps.liabilityCapNgn ?? null,
      coverNgn, coverRequired, optionalCoverNgn, proofOfDelivery: caps.podType ?? 'UNKNOWN', supportsHandoverCode,
      proofMode: supportsHandoverCode ? 'HANDOVER_CODE' : 'COURIER_POD_AND_BUYER',
      sameDay: q.etaHours !== undefined && q.etaHours <= SAME_DAY_MAX_HOURS, tags: [] });
  }
  const eta = (q: Quote) => q.etaHours ?? Number.POSITIVE_INFINITY;
  const byPrice = (a: RoutedQuote, b: RoutedQuote) => a.totalNgn - b.totalNgn || eta(a) - eta(b);
  const bySpeed = (a: RoutedQuote, b: RoutedQuote) => eta(a) - eta(b) || a.totalNgn - b.totalNgn;
  if (kept.length) {
    kept.slice().sort(byPrice)[0].tags.push('cheapest');
    const fastest = kept.slice().sort(bySpeed)[0];
    if (Number.isFinite(eta(fastest))) fastest.tags.push('fastest');
    // Recommended: cheapest among couriers that accept the buyer's code, else the cheapest overall.
    const withCode = kept.filter(q => q.supportsHandoverCode);
    (withCode.length ? withCode : kept).slice().sort(byPrice)[0].tags.push('recommended');
  }
  const order = input.sort ?? 'price';
  kept.sort(order === 'speed' ? bySpeed : order === 'best'
    ? (a, b) => Number(b.supportsHandoverCode) - Number(a.supportsHandoverCode) || byPrice(a, b) : byPrice);
  return { quotes: kept, hidden };
}
