import { RULES } from './rules';

/**
 * Admin-Overview panels worked out from the records themselves (table reads, at most INSIGHT_CAP rows per source;
 * `capped` says when a source had more). The running totals (overview-rollup.ts) only count what streams in, so these
 * read the tables directly instead, and are cached for a few minutes by the caller.
 */
export const INSIGHT_CAP = 20_000;

/**
 * Cost rules for "Fees and what they cost". VAT is 7.5% of the Cleer fee (Nigeria VAT). The per-message costs are what
 * one text (Termii) and one WhatsApp template message (Meta, Nigeria) cost Cleer: confirm against the current invoices.
 */
export const OVERVIEW_COST_RULES = { vatRate: 0.075, smsNgn: 5, whatsappNgn: 10 } as const;

type Row = Record<string, any>;
export type Page = { data?: Row[] | null; errors?: unknown; nextToken?: string | null };
/** Every page of a list, up to `cap` rows. */
export async function capped(fetch: (nextToken?: string | null) => Promise<Page>, cap = INSIGHT_CAP) {
  const rows: Row[] = [];
  let token: string | null | undefined;
  do {
    const page = await fetch(token);
    if (page.errors) throw new Error('LOAD_FAILED|The overview figures could not be read. Try again.');
    rows.push(...page.data ?? []); token = page.nextToken;
  } while (token && rows.length < cap);
  return { rows: rows.slice(0, cap), capped: !!token || rows.length > cap };
}

const inPeriod = (iso: unknown, from: string | null) => !from || String(iso ?? '') >= from;
const median = (xs: number[]) => {
  if (!xs.length) return null;
  const s = [...xs].sort((a, b) => a - b), m = s.length >> 1;
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
};
const minutesBetween = (a: unknown, b: unknown) => {
  const ms = Date.parse(String(b ?? '')) - Date.parse(String(a ?? ''));
  return Number.isFinite(ms) && ms >= 0 ? ms / 60000 : null;
};
const tally = (xs: string[]) => {
  const out = new Map<string, number>();
  for (const x of xs) out.set(x, (out.get(x) ?? 0) + 1);
  return [...out.entries()].map(([name, count]) => ({ name, count })).sort((a, b) => b.count - a.count || a.name.localeCompare(b.name));
};
const rate = (part: number, whole: number) => whole > 0 ? Math.round(1000 * part / whole) / 10 : null;
const verified = (u: Row) => ['NIN', 'BUSINESS'].includes(u?.kycTier);
const DAY = 86_400_000;

/** The fee rule as the console states it, read from the live fee config. */
export function feeRuleLine(rules = RULES) {
  const f = rules.fees, free = rules.proposals.firstDealsFree;
  const n = (v: number) => v.toLocaleString('en-NG');
  return `${f.gatewayRate * 100}% + ₦${n(f.flat)} per deal, at least ₦${n(f.min)}, at most ₦${n(f.cap)}` +
    (free.on ? `. A buyer's first ${free.deals === 1 ? 'deal is' : `${free.deals} deals are`} free (fee up to ₦${n(free.maxFeePerDeal)}).` : '.');
}

/**
 * Fees charged − provider charges − VAT − message costs = left for Cleer. Fees waived on free first deals were never
 * charged, and the provider charge on those deals is already in the provider charges, so they are shown, not taken off.
 */
export function feesBreakdown(a: { cleerRevenue: number; gatewayFees: number; feesWaived?: number }, messages: { sms: number; whatsapp: number } | null, rules = OVERVIEW_COST_RULES) {
  const round = (v: number) => Math.round(v * 100) / 100;
  const vat = round(a.cleerRevenue * rules.vatRate);
  const messageCost = messages ? round(messages.sms * rules.smsNgn + messages.whatsapp * rules.whatsappNgn) : null;
  return { charged: a.cleerRevenue, providerCharges: a.gatewayFees, vat, vatRate: rules.vatRate, messageCost, smsNgn: rules.smsNgn, whatsappNgn: rules.whatsappNgn,
    messages, feesWaived: a.feesWaived ?? 0, left: round(a.cleerRevenue - a.gatewayFees - vat - (messageCost ?? 0)), rule: feeRuleLine() };
}

/** Sign-up funnel for people who started in the period: phone → code → NIN found → selfie matched → account created. */
export function signupFunnel(cognitoUsers: Row[], staffIds: Set<string>, ids: Row[], profiles: Row[], from: string | null) {
  const sub = (u: Row) => u.Attributes?.find((a: Row) => a.Name === 'sub')?.Value as string | undefined;
  const cohort = cognitoUsers.filter(u => sub(u) && !staffIds.has(sub(u)!) && inPeriod(new Date(u.UserCreateDate ?? 0).toISOString(), from));
  const subs = new Set(cohort.map(u => sub(u)!));
  const confirmed = new Set(cohort.filter(u => u.UserStatus !== 'UNCONFIRMED').map(u => sub(u)!));
  const byUser = new Map<string, Row[]>();
  for (const v of ids) if (subs.has(v.userId)) byUser.set(v.userId, [...byUser.get(v.userId) ?? [], v]);
  const ninFound = [...byUser.entries()].filter(([u, vs]) => confirmed.has(u) && vs.some(v => v.failureReason !== 'NIN_NOT_FOUND' && v.status !== 'PENDING')).map(([u]) => u);
  const selfie = ninFound.filter(u => byUser.get(u)!.some(v => v.status === 'VERIFIED'));
  const profileIds = new Set(profiles.map(p => p.id));
  const created = [...confirmed].filter(u => profileIds.has(u));
  const failures = tally([...byUser.values()].flatMap(vs => vs.filter(v => v.status === 'FAILED' || v.status === 'MANUAL_REVIEW').map(v => String(v.failureReason ?? (v.status === 'MANUAL_REVIEW' ? 'MANUAL_REVIEW' : 'UNKNOWN')))));
  const codeNotEntered = cohort.length - confirmed.size;
  return {
    stages: [{ stage: 'phone', count: cohort.length }, { stage: 'code', count: confirmed.size }, { stage: 'ninFound', count: ninFound.length },
      { stage: 'selfieMatched', count: selfie.length }, { stage: 'accountCreated', count: created.length }],
    failures: codeNotEntered > 0 ? [{ name: 'CODE_NOT_ENTERED', count: codeNotEntered }, ...failures] : failures,
  };
}

/** Accounts still without a verified NIN/BVN, how many staff asked to verify, how many did since, how many are frozen. */
export function accountsWithoutNin(users: Row[], staffIds: Set<string>, asks: Row[]) {
  const customers = users.filter(u => !staffIds.has(u.id) && u.accountType !== 'EXTERNAL_RIDER' && u.accountStatus !== 'CLOSED');
  const byId = new Map(customers.map(u => [u.id, u]));
  const askedAt = new Map<string, string>();
  for (const a of asks) if (a.targetId && byId.has(a.targetId) && (!askedAt.has(a.targetId) || String(a.createdAt) < askedAt.get(a.targetId)!)) askedAt.set(a.targetId, String(a.createdAt ?? ''));
  const without = customers.filter(u => !verified(u));
  return {
    total: without.length,
    notified: askedAt.size,
    verifiedSinceAsked: [...askedAt.entries()].filter(([id, at]) => { const u = byId.get(id)!; return verified(u) && (!u.ninVerifiedAt || String(u.ninVerifiedAt) >= at); }).length,
    frozen: without.filter(u => ['FROZEN', 'SUSPENDED'].includes(u.accountStatus)).length,
  };
}

/** Delivery methods used in the period, and on how many of each the buyer's handover code was entered. */
export function deliveryMethods(shipments: Row[], codeShipmentIds: Set<string>, from: string | null) {
  const out = new Map<string, { method: string; count: number; codeUsed: number }>();
  for (const s of shipments) {
    if (!inPeriod(s.createdAt, from)) continue;
    const m = String(s.method ?? 'UNKNOWN');
    const row = out.get(m) ?? { method: m, count: 0, codeUsed: 0 };
    row.count++; if (codeShipmentIds.has(s.id)) row.codeUsed++;
    out.set(m, row);
  }
  return [...out.values()].sort((a, b) => b.count - a.count);
}

/** Disputes raised in the period: by reason, and how the decided ones ended. */
export function disputeSplit(disputes: Row[], from: string | null) {
  const list = disputes.filter(d => inPeriod(d.createdAt, from));
  const outcome = (d: Row) => d.status === 'DISMISSED' ? 'DISMISSED' : d.status === 'RESOLVED' ? String(d.decision ?? 'RESOLVED') : 'OPEN';
  return { total: list.length, byReason: tally(list.map(d => String(d.reason ?? 'OTHER').slice(0, 60))).slice(0, 8), outcomes: tally(list.map(outcome)) };
}

/** Where deliveries went in the period, by the drop-off's state. */
export function topCities(shipments: Row[], from: string | null) {
  return tally(shipments.filter(s => inPeriod(s.createdAt, from) && s.dropoff?.state).map(s => String(s.dropoff.state).trim())).slice(0, 8);
}

/** Sellers with the most money released to them on deals made in the period. */
export function topSellers(agreements: Row[], from: string | null, limit = 5) {
  const by = new Map<string, { sellerId: string; value: number; count: number }>();
  for (const a of agreements) {
    if (a.status !== 'RELEASED' || !a.recipientId || !inPeriod(a.createdAt, from)) continue;
    const row = by.get(a.recipientId) ?? { sellerId: a.recipientId, value: 0, count: 0 };
    row.value += Number(a.amount ?? 0); row.count++;
    by.set(a.recipientId, row);
  }
  return [...by.values()].sort((a, b) => b.value - a.value || b.count - a.count).slice(0, limit);
}

/** Payout, card payment and support response health in the period. */
export function operationsHealth(input: { payouts: Row[]; transactions: Row[]; messages: Row[]; users: Row[]; staffIds: Set<string>; from: string | null; now: number }) {
  const { from } = input;
  const payouts = input.payouts.filter(p => inPeriod(p.createdAt, from) && ['SUCCESSFUL', 'FAILED'].includes(p.status));
  const ok = payouts.filter(p => p.status === 'SUCCESSFUL');
  const payoutMinutes = ok.map(p => minutesBetween(p.createdAt, p.settledAt)).filter((v): v is number => v !== null);
  const cards = input.transactions.filter(t => t.paymentMethodType === 'CARD' && ['SUCCESSFUL', 'FAILED'].includes(t.status) && inPeriod(t.createdAt, from));
  // First reply: a customer's first message in a chat to the first message a staff member sent after it.
  const byThread = new Map<string, Row[]>();
  for (const m of input.messages) if (m.threadId && ['USER', 'ADMIN'].includes(m.sender)) byThread.set(m.threadId, [...byThread.get(m.threadId) ?? [], m]);
  const replies: number[] = [];
  for (const list of byThread.values()) {
    const sorted = list.sort((a, b) => String(a.createdAt).localeCompare(String(b.createdAt)));
    const asked = sorted.find(m => m.sender === 'USER' && inPeriod(m.createdAt, from));
    const answered = asked && sorted.find(m => m.sender === 'ADMIN' && String(m.createdAt) >= String(asked.createdAt));
    const mins = answered ? minutesBetween(asked!.createdAt, answered.createdAt) : null;
    if (mins !== null) replies.push(mins);
  }
  const cutoff = new Date(input.now - 30 * DAY).toISOString();
  const inactive = input.users.filter(u => !input.staffIds.has(u.id) && u.accountStatus !== 'CLOSED' && u.accountType !== 'EXTERNAL_RIDER'
    && String(u.createdAt ?? '') < cutoff && (!u.lastDealAt || String(u.lastDealAt) < cutoff)).length;
  return {
    payoutSuccessRate: rate(ok.length, payouts.length), payouts: payouts.length,
    medianPayoutMinutes: median(payoutMinutes), cardFailureRate: rate(cards.filter(t => t.status === 'FAILED').length, cards.length), cardPayments: cards.length,
    medianFirstReplyMinutes: median(replies), repliesMeasured: replies.length,
    // Nothing records an amount stopped by a fraud check (risk cases carry no amount), so this is not shown as a number.
    fraudBlocked: null, fraudBlockedNote: 'Not tracked yet',
    inactive30: inactive,
  };
}

/** Text and WhatsApp notifications Cleer sent in the period (activity notices; sign-in codes are not recorded). */
export function messageCounts(deliveries: Row[], from: string | null) {
  const sent = deliveries.filter(d => d.status === 'SENT' && inPeriod(d.createdAt, from));
  return { sms: sent.filter(d => d.channel === 'sms').length, whatsapp: sent.filter(d => d.channel === 'whatsapp').length };
}
