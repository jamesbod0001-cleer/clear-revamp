import { listAll } from './list-all';

/**
 * Days couriers are not moving: public holidays, sit-at-home days, elections, curfews, strikes. Staff keep the list
 * (admin action nonDeliveryDay.add). A day applies everywhere (`state: '*'`) or in one state.
 * Delivery deadlines stop counting on these days, so nobody is cancelled or released against because of them.
 */
export type NonDeliveryDay = { date: string; state: string };
const DAY_MS = 86_400_000;
const lagosDayStart = (date: string) => Date.parse(`${date}T00:00:00+01:00`);

/** The states a deal's delivery touches, from the address the buyer gave and the shipment's pickup and drop-off. */
export function dealStates(agreement: any, shipment?: any): string[] {
  const out = new Set<string>();
  const add = (place: any) => { const s = typeof place?.state === 'string' ? place.state.trim().toLowerCase() : ''; if (s) out.add(s); };
  try { const q = typeof agreement?.deliveryQuote === 'string' ? JSON.parse(agreement.deliveryQuote) : agreement?.deliveryQuote; add(q?.dropoff); } catch { /* no quote */ }
  // The buyer's address is stored encrypted; inside Nigeria its area is the state, which is all that matters here.
  if (agreement?.goodsDestination !== 'shippedAbroad') add({ state: agreement?.deliveryDropoffArea });
  for (const key of ['pickup', 'dropoff']) {
    try { add(typeof shipment?.[key] === 'string' ? JSON.parse(shipment[key]) : shipment?.[key]); } catch { /* not an address */ }
  }
  return [...out];
}

/**
 * A deadline pushed back by every non-delivery day that falls between `startMs` and the deadline. Days are taken in
 * order, so a day that only falls inside the window because an earlier one extended it still counts.
 */
export function pausedDeadline(deadlineMs: number, startMs: number, days: NonDeliveryDay[], states: string[] = []): number {
  if (!Number.isFinite(deadlineMs) || !Number.isFinite(startMs)) return deadlineMs;
  const wanted = new Set(states.map(s => s.toLowerCase()));
  const applies = [...new Set(days.filter(d => d.state === '*' || wanted.has(String(d.state).toLowerCase())).map(d => d.date))]
    .map(lagosDayStart).filter(Number.isFinite).sort((a, b) => a - b);
  let end = deadlineMs;
  for (const dayStart of applies) {
    const dayEnd = dayStart + DAY_MS;
    if (dayEnd <= startMs || dayStart >= end) continue;
    end += dayEnd - Math.max(dayStart, startMs); // only the part of the day inside the window
  }
  return end;
}

/** Days from two weeks back onwards: enough for any open delivery window, and a short list. */
export async function loadNonDeliveryDays(client: any, nowMs = Date.now()): Promise<NonDeliveryDay[]> {
  const since = new Date(nowMs - 14 * DAY_MS).toISOString().slice(0, 10);
  const rows = await listAll<any>((nextToken) => client.models.NonDeliveryDay.list({ filter: { date: { ge: since } }, limit: 500, nextToken }));
  return rows.map(r => ({ date: r.date, state: r.state ?? '*' }));
}
