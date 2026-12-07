import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, PutCommand } from '@aws-sdk/lib-dynamodb';
import { RULES } from './rules';
import { nigerianState } from './nigerian-states';

const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const E = RULES.deliveryEstimate;
/** Price history lives in the general key-value table (id key, TTL) the rate limits use: no schema change. */
const routeKey = (from: string, to: string) => `DLVRATE#${from.toLowerCase()}|${to.toLowerCase()}`;
const KEEP_DAYS = 180;

/**
 * Remembers the cheapest courier price Cleer was given for a route, so the next buyer on it sees what delivery
 * usually costs before anyone has accepted. Never fails the caller: a missed sample only makes the range less fresh.
 */
export async function recordDeliveryPrice(fromState: unknown, toState: unknown, priceNgn: number, store: any = db, table = process.env.AI_BUDGET_TABLE) {
  const from = nigerianState(fromState), to = nigerianState(toState);
  if (!table || !from || !to || !(priceNgn > 0)) return;
  try {
    const key = routeKey(from, to);
    const old = (await store.send(new GetCommand({ TableName: table, Key: { id: key } }))).Item;
    const prices = [...(Array.isArray(old?.prices) ? old.prices : []), Math.round(priceNgn)].slice(-E.keep);
    await store.send(new PutCommand({ TableName: table, Item: { id: key, prices, expiresAt: Math.floor(Date.now() / 1000) + KEEP_DAYS * 86_400 } }));
  } catch { /* best effort */ }
}

/** The 20th to 80th percentile, rounded to the nearest ₦100. */
function band(prices: number[]): [number, number] {
  const s = [...prices].sort((a, b) => a - b);
  const at = (q: number) => s[Math.min(s.length - 1, Math.max(0, Math.round(q * (s.length - 1))))];
  const r = (n: number) => Math.round(n / 100) * 100;
  return [r(at(0.2)), r(at(0.8))];
}

/**
 * What delivery from `fromState` (the seller's, when known; else the buyer's own) to `toState` usually costs, and
 * whether that is a heavy share of the item so the buyer can be offered meeting up instead.
 */
export async function deliveryEstimate(p: { fromState?: unknown; toState: unknown; itemNgn?: number }, store: any = db, table = process.env.AI_BUDGET_TABLE) {
  const to = nigerianState(p.toState);
  if (!to) return null;
  const from = nigerianState(p.fromState) ?? to;
  let prices: number[] = [];
  if (table) {
    try { prices = ((await store.send(new GetCommand({ TableName: table, Key: { id: routeKey(from, to) } }))).Item?.prices ?? []).filter((n: unknown) => typeof n === 'number' && n > 0); }
    catch { prices = []; }
  }
  const recent = prices.length >= E.minSamples;
  const [low, high] = recent ? band(prices) : [...(from === to ? E.sameState : E.otherState)];
  const item = Number(p.itemNgn ?? 0);
  return { fromState: from, toState: to, low, high, basis: recent ? 'recent' as const : 'typical' as const, samples: prices.length,
    heavy: item > 0 && low > item * E.heavyShare };
}
