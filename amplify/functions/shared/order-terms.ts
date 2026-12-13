// Made-to-order deposits and jobs in stages. Mirror: packages/cleer_core/lib/config/order_terms.dart.
// The app sends the terms with a new deal; createAgreement keeps them on Agreement.orderTerms only when they agree
// with the deal's own stages, so what both sides read is what the money actually does.
import { RULES } from './rules';

const O = RULES.orders;
const DAY_MS = 86_400_000;

export const ORDER_KINDS = ['cake', 'owambeFood', 'asoEbi', 'makeup', 'photoVideo', 'entertainment', 'rentals', 'hair', 'other'] as const;
export const STAGE_TRIGGERS = ['START', 'APPROVE', 'DATE'] as const;

const isDay = (v: unknown): v is string => typeof v === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(v) && new Date(`${v}T00:00:00Z`).toISOString().slice(0, 10) === v;
export const addDays = (day: string, n: number) => new Date(Date.parse(`${day}T00:00:00Z`) + n * DAY_MS).toISOString().slice(0, 10);
const daysBetween = (from: string, to: string) => Math.round((Date.parse(`${to}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`)) / DAY_MS);
const kobo = (n: number) => Math.round(n * 100) / 100;

/** The deposit on a price: a whole naira amount. */
export const depositOf = (price: number, percent: number) => Math.round(price * percent / 100);

/** Whole-naira parts of `total` by `percents`; the last takes the remainder. */
export function splitByPercents(total: number, percents: readonly number[]): number[] {
  const out: number[] = [];
  let used = 0;
  for (let i = 0; i < percents.length - 1; i++) { const part = Math.round(total * percents[i] / 100); out.push(part); used += part; }
  out.push(kobo(total - used));
  return out;
}

/** The most days before collection a seller may start: longer for an Excellent trust score. */
export const maxStartDays = (trustScore?: number | null) => (trustScore ?? 0) >= O.depositEarlyStartTrustMin ? O.depositStartDaysMaxExcellent : O.depositStartDaysMax;

export type CancelOutcome = { backToBuyer: number; sellerKeeps: number; notOwed: number; started: boolean };

/** A deposit deal cancelled by the customer on Lagos day `today`, having paid `paid`. */
export function depositCancelOutcome(t: { price: number; deposit: number; startDate: string }, today: string, paid: number): CancelOutcome {
  const started = today >= t.startDate;
  const keeps = started ? Math.min(paid, t.deposit) : 0;
  return { backToBuyer: kobo(paid - keeps), sellerKeeps: keeps, notOwed: kobo(t.price - paid), started };
}

/** The three parts of an event and their dates, counted from the day the first part was paid and the event day. */
export function eventPlan(total: number, eventDate: string, paidDate: string) {
  const [deposit, shopping, balance] = splitByPercents(total, O.eventPartPercents);
  return {
    parts: [
      { amount: deposit, due: paidDate, release: addDays(paidDate, O.eventDepositHoldDays), trigger: 'DATE' },
      { amount: shopping, due: addDays(eventDate, -O.eventShoppingDueDaysBefore), release: addDays(eventDate, -O.eventShoppingReleaseDaysBefore), trigger: 'DATE' },
      { amount: balance, due: addDays(eventDate, -O.eventBalanceDueDaysBefore), release: null, trigger: 'APPROVE' },
    ],
    earlyCancelKeep: Math.round(deposit * O.eventEarlyCancelKeepPercent / 100),
  };
}

/** An event cancelled by the customer: a small share before the deposit is released, then the deposit, then shopping too. */
export function eventCancelOutcome(total: number, eventDate: string, paidDate: string, today: string, paid: number): CancelOutcome {
  const { parts, earlyCancelKeep } = eventPlan(total, eventDate, paidDate);
  const tier = today >= parts[1].due ? parts[0].amount + parts[1].amount : today >= (parts[0].release as string) ? parts[0].amount : earlyCancelKeep;
  const keeps = Math.min(paid, tier);
  return { backToBuyer: kobo(paid - keeps), sellerKeeps: keeps, notOwed: kobo(total - paid), started: today >= (parts[0].release as string) };
}

type Stage = { name: string; amount: number; expectedReleaseDate: string };

/**
 * The terms the app sent with a new deal, checked against the deal itself. Returns the fields to store, a refusal
 * code, or nothing when no terms were sent. `today` is the Lagos day; `trustScore` the seller's.
 */
export function orderTermsAtCreate(raw: unknown, deal: { amount: number; disbursementType: string; initiatorRole: string }, milestones: Stage[], today: string, trustScore?: number | null):
  { orderTerms?: string } | { refusal: string } {
  if (raw == null) return {};
  if (typeof raw !== 'object' || Array.isArray(raw)) return { refusal: 'INVALID_ORDER_TERMS' };
  const t = raw as Record<string, any>;
  // Only a seller's staged payment request carries order terms: they describe how the stages are released.
  if (deal.initiatorRole !== 'RECIPIENT' || deal.disbursementType !== 'MILESTONES') return { refusal: 'INVALID_ORDER_TERMS' };
  const order = t.order == null ? undefined : (ORDER_KINDS as readonly string[]).includes(t.order) ? t.order : null;
  if (order === null) return { refusal: 'INVALID_ORDER_TERMS' };

  if (t.kind === 'DEPOSIT') {
    const percent = Number(t.percent);
    if (!Number.isInteger(percent) || percent < O.depositPercentMin || percent > O.depositPercentMax) return { refusal: 'INVALID_DEPOSIT' };
    if (!isDay(t.startDate) || !isDay(t.collectionDate) || milestones.length !== 2) return { refusal: 'INVALID_DEPOSIT' };
    const deposit = depositOf(deal.amount, percent);
    const days = daysBetween(t.startDate, t.collectionDate);
    if (t.startDate <= today || days < 1 || days > maxStartDays(trustScore)) return { refusal: 'INVALID_DEPOSIT_DATES' };
    // The deposit stage is the first, due on the start day; the balance is the rest, due at collection.
    if (Math.abs(milestones[0].amount - deposit) > 0.009 || milestones[0].expectedReleaseDate !== t.startDate ||
      milestones[1].expectedReleaseDate !== t.collectionDate) return { refusal: 'INVALID_DEPOSIT' };
    const time = typeof t.collectionTime === 'string' && /^([01]\d|2[0-3]):[0-5]\d$/.test(t.collectionTime) ? t.collectionTime : undefined;
    return { orderTerms: JSON.stringify({ kind: 'DEPOSIT', ...(order ? { order } : {}), percent, deposit, startDate: t.startDate, collectionDate: t.collectionDate, ...(time ? { collectionTime: time } : {}) }) };
  }

  if (t.kind === 'STAGED') {
    const stages = Array.isArray(t.stages) ? t.stages : [];
    if (stages.length !== milestones.length || stages.some((s: any) => !(STAGE_TRIGGERS as readonly string[]).includes(s?.trigger))) return { refusal: 'INVALID_ORDER_TERMS' };
    const money = (v: unknown) => v == null ? undefined : Number.isFinite(Number(v)) && Number(v) >= 0 && Number(v) <= deal.amount ? kobo(Number(v)) : null;
    const materials = money(t.materials), labour = money(t.labour);
    if (materials === null || labour === null) return { refusal: 'INVALID_ORDER_TERMS' };
    if (materials != null && labour != null && Math.abs(materials + labour - deal.amount) > 0.009) return { refusal: 'INVALID_ORDER_TERMS' };
    let measurements: Record<string, string> | undefined;
    if (t.measurements != null) {
      if (typeof t.measurements !== 'object' || Array.isArray(t.measurements)) return { refusal: 'INVALID_ORDER_TERMS' };
      const entries = Object.entries(t.measurements).filter(([k, v]) => typeof k === 'string' && typeof v === 'string' && k.trim() && String(v).trim()).slice(0, 12);
      measurements = Object.fromEntries(entries.map(([k, v]) => [k.trim().slice(0, 24), String(v).trim().slice(0, 12)]));
    }
    const day = (v: unknown) => v == null ? undefined : isDay(v) && v >= today ? v : null;
    const readyDate = day(t.readyDate), eventDate = day(t.eventDate);
    if (readyDate === null || eventDate === null) return { refusal: 'INVALID_ORDER_TERMS' };
    const style = typeof t.style === 'string' && t.style.trim() ? t.style.trim().slice(0, 200) : undefined;
    return { orderTerms: JSON.stringify({ kind: 'STAGED', ...(order ? { order } : {}), stages: stages.map((s: any) => ({ trigger: s.trigger })),
      ...(materials != null ? { materials } : {}), ...(labour != null ? { labour } : {}), ...(measurements && Object.keys(measurements).length ? { measurements } : {}),
      ...(style ? { style } : {}), ...(readyDate ? { readyDate } : {}), ...(eventDate ? { eventDate } : {}) }) };
  }
  return { refusal: 'INVALID_ORDER_TERMS' };
}
