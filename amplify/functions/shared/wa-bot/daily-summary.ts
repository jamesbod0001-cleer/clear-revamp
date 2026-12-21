/**
 * The seller's daily summary on WhatsApp (DAILY ON / DAILY OFF in the chat, chat-tools.ts). At 8pm Lagos time each
 * seller who asked for it, and who sold that day, gets one message: orders today, money held, money paid out today and
 * items running low. Nothing is sent on a day with no sales.
 *
 * It runs inside the existing half-hourly restock run of evaluate-deadlines (no new schedule): only the run that lands
 * in 20:00–20:29 Lagos does anything, and each seller is claimed once a day, so a retried or doubled run sends nothing twice.
 * It goes as an approved template (WhatsApp only allows a template outside the 24-hour window): WA_TPL_DAILY
 * (`cleer_daily_summary`, to be approved) when set, else the approved update template WA_TPL_UPDATE (`cleer_deal_update`:
 * "Hi {{1}} · *{{2}}* · {{3}} · Reply MENU…"). Never to a number that said STOP, or that is no longer connected.
 */
type Row = Record<string, any>;
export const DAILY = { hour: 20, windowMin: 30, max: 500 } as const;
const HELD = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'];
const NOT_A_SALE = ['DRAFT', 'CANCELLED', 'REJECTED', 'AWAITING_RECIPIENT'];
const DAY = 86_400_000, HOUR = 3_600_000;
const MONEY = (n: number) => '₦' + Math.round(n).toLocaleString('en-NG');
const amount = (a: Row) => typeof a.amount === 'number' && a.amount > 0 && a.currency !== 'USD' ? a.amount : 0;

/** True only in the 8pm Lagos run. */
export const summaryDue = (now: number) => { const d = new Date(now + HOUR); return d.getUTCHours() === DAILY.hour && d.getUTCMinutes() < DAILY.windowMin; };
/** Lagos midnight to midnight, as ISO times. */
export function lagosDay(now: number) {
  const d = new Date(now + HOUR), start = Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()) - HOUR;
  return { date: d.toISOString().slice(0, 10), from: new Date(start).toISOString(), until: new Date(start + DAY).toISOString() };
}

export type DayStats = { orders: number; held: number; paidOut: number; low: { title: string; stock: number }[]; partial: boolean };

async function pages(query: (t?: string) => Promise<any>, max = 5) {
  const rows: Row[] = []; let token: string | undefined;
  for (let i = 0; i < max; i++) {
    const p = await query(token);
    if (p?.errors?.length || !Array.isArray(p?.data)) throw new Error('READ_FAILED');
    rows.push(...p.data);
    if (!p.nextToken) return { rows, partial: false };
    token = p.nextToken;
  }
  return { rows, partial: true };
}

/** The seller's own numbers for the Lagos day: their deals (as seller) from the last 60 days, and their shop's items. */
export async function sellerDay(client: any, uid: string, now: number): Promise<DayStats> {
  const { from, until } = lagosDay(now);
  const since = new Date(Date.parse(from) - 60 * DAY).toISOString();
  const r = await pages(t => client.models.Agreement.agreementsBySellerAndDate({ recipientId: uid, createdAt: { between: [since, until] } }, { limit: 100, nextToken: t }));
  const mine = [...new Map(r.rows.filter(a => a?.recipientId === uid && typeof a.id === 'string').map(a => [a.id, a])).values()];
  const today = (iso: unknown) => typeof iso === 'string' && iso >= from && iso < until;
  const orders = mine.filter(a => today(a.createdAt) && !NOT_A_SALE.includes(a.status)).length;
  const held = mine.filter(a => HELD.includes(a.status)).reduce((s, a) => s + amount(a), 0);
  const paidOut = mine.filter(a => a.status === 'RELEASED' && today(a.releasedAt ?? a.updatedAt)).reduce((s, a) => s + amount(a), 0);
  let low: DayStats['low'] = [];
  const shop = (await client.models.Storefront.storefrontByOwner({ ownerId: uid })).data?.find((s: Row) => s?.ownerId === uid);
  if (shop) {
    const items = await pages(t => client.models.Listing.listingsByStorefront({ storefrontId: shop.id }, { limit: 100, nextToken: t }), 2).catch(() => ({ rows: [] as Row[] }));
    low = items.rows.filter(l => l?.ownerId === uid && l.active === true && Number.isInteger(l.stock) && l.stock >= 0 && l.stock <= 3 && typeof l.title === 'string')
      .sort((a, b) => a.stock - b.stock).slice(0, 3).map(l => ({ title: String(l.title).slice(0, 30), stock: l.stock }));
  }
  return { orders, held, paidOut, low, partial: r.partial };
}

/** The template's detail line ({{3}}): under 250 characters, one line. */
export function summaryLine(s: DayStats) {
  return [`${s.orders} new order${s.orders === 1 ? '' : 's'} today`, `${MONEY(s.held)} held for you`, `${MONEY(s.paidOut)} paid out today`,
    s.low.length ? `Low stock: ${s.low.map(l => `${l.title} (${l.stock})`).join(', ')}` : 'No items running low',
    'Send DAILY OFF to stop'].join(' · ').slice(0, 250);
}

export interface DailyDeps {
  client: any;
  optedIn(): Promise<string[]>;
  /** Still opted in (the seller's own row, not just the list). */
  isOn(userId: string): Promise<boolean>;
  /** The seller's connected WhatsApp number, or null. */
  number(userId: string): Promise<string | null>;
  /** STOP said on that number. */
  quiet(number: string): Promise<boolean>;
  /** True the first time for this key. */
  claim(key: string): Promise<boolean>;
  send(to: string, data: Record<string, string>): Promise<unknown>;
  firstName(userId: string): Promise<string>;
}

export async function runDailySummaries(d: DailyDeps, now = Date.now()) {
  const out = { due: summaryDue(now), sent: 0, skipped: 0, failed: 0 };
  if (!out.due) return out;
  const { date } = lagosDay(now);
  for (const uid of (await d.optedIn()).slice(0, DAILY.max)) {
    try {
      if (!(await d.isOn(uid))) { out.skipped++; continue; }
      const to = await d.number(uid);
      if (!to || await d.quiet(to)) { out.skipped++; continue; }
      const stats = await sellerDay(d.client, uid, now);
      if (stats.orders === 0 && stats.paidOut === 0) { out.skipped++; continue; }
      if (!(await d.claim(`daily-summary:${uid}:${date}`))) { out.skipped++; continue; }
      await d.send(to, { '1': (await d.firstName(uid).catch(() => '')).slice(0, 40) || 'there', '2': 'Your day on Cleer', '3': summaryLine(stats) });
      out.sent++;
    } catch { out.failed++; }
  }
  return out;
}
