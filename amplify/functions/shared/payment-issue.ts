// When a payment goes wrong: too little, too much, from someone else's account, or pulled back by the buyer's bank.
// Each is kept on the deal as one `paymentIssue` record (Agreement.paymentIssue, read-only to both people), so the app
// can show the buyer and the seller the same facts. Money decisions stay where they were: an underpaid charge never
// funds a deal (funding-check.ts), extra money and unknown senders go back through a staff refund case, and a reversal
// keeps the existing chargeback hold (chargeback.ts).
import { RULES } from './rules';
import { nameMatchScore, NAME_MATCH_AUTO } from './name-match';

export type PaymentIssueKind = 'UNDERPAID' | 'OVERPAID' | 'NAME_CHECK' | 'REVERSED';
export type PaymentIssueState = 'OPEN' | 'RESOLVED' | 'REFUNDING';
export type PayerAnswer = 'FAMILY' | 'BUSINESS' | 'UNKNOWN';
export const PAYER_ANSWERS: readonly PayerAnswer[] = ['FAMILY', 'BUSINESS', 'UNKNOWN'];

export interface PaymentIssue {
  kind: PaymentIssueKind;
  state: PaymentIssueState;
  /** What arrived (or, for a reversal, what was pulled back). */
  received: number;
  /** What the deal needed: the deal amount plus the buyer's share of the fee. */
  needed: number;
  currency: string;
  chargeId?: string | null;
  /** When it happened, ISO. */
  at: string;
  /** Top up by (underpaid) or pay again by (reversed), ISO. */
  deadline?: string | null;
  /** The name on the account the money came from (name check only). Shown to the buyer, never to the seller. */
  payerName?: string | null;
  answer?: PayerAnswer | null;
}

const kobo = (n: number) => Math.round(n * 100);
const iso = (ms: number) => new Date(ms).toISOString();

/** How a collected amount compares with what the deal needed, to the kobo. */
export function fundingGap(received: number, needed: number): { kind: 'EXACT' | 'SHORT' | 'OVER'; difference: number } {
  const diff = kobo(received) - kobo(needed);
  if (diff === 0) return { kind: 'EXACT', difference: 0 };
  return { kind: diff < 0 ? 'SHORT' : 'OVER', difference: Math.abs(diff) / 100 };
}

export function underpaidIssue(received: number, needed: number, currency: string, atMs: number, chargeId?: string | null): PaymentIssue {
  return { kind: 'UNDERPAID', state: 'OPEN', received, needed, currency, chargeId: chargeId ?? null, at: iso(atMs),
    deadline: iso(atMs + RULES.paymentIssues.underpaidTopUpMs) };
}

/** Extra money on a deal that was otherwise paid in full: the deal goes on and the extra goes back. */
export function overpaidIssue(received: number, needed: number, currency: string, atMs: number, chargeId?: string | null): PaymentIssue | null {
  const gap = fundingGap(received, needed);
  // Under a naira is rounding between the provider and us, not money anyone meant to send.
  if (gap.kind !== 'OVER' || gap.difference < 1) return null;
  return { kind: 'OVERPAID', state: 'REFUNDING', received, needed, currency, chargeId: chargeId ?? null, at: iso(atMs) };
}

export function reversedIssue(amount: number, needed: number, currency: string, atMs: number, chargeId?: string | null): PaymentIssue {
  return { kind: 'REVERSED', state: 'OPEN', received: amount, needed, currency, chargeId: chargeId ?? null, at: iso(atMs),
    deadline: iso(atMs + RULES.paymentIssues.reversalRepayMs) };
}

export function nameCheckIssue(received: number, needed: number, currency: string, atMs: number, payerName: string, chargeId?: string | null): PaymentIssue {
  return { kind: 'NAME_CHECK', state: 'OPEN', received, needed, currency, chargeId: chargeId ?? null, at: iso(atMs), payerName: payerName.trim() };
}

/**
 * The name on the bank account a transfer came from, as the provider reports it, or null when it doesn't say.
 * Hosted (v3) transfer charges put it in meta.originatorname; direct (v4) charges in payment_method details.
 */
export function chargePayerName(charge: any): string | null {
  const candidates = [
    charge?.meta?.originatorname, charge?.meta?.originator_name,
    charge?.payment_method_details?.bank_transfer?.originator_name, charge?.payment_method?.bank_transfer?.originator_name,
    charge?.payment_method_details?.bank_transfer?.account_name,
  ];
  for (const c of candidates) if (typeof c === 'string' && c.trim().length >= 3) return c.trim();
  return null;
}

/**
 * Whether the sender's name is the buyer's. UNKNOWN when either name is missing, so a provider that leaves the name
 * out never holds anyone's money. A close match (banks write names their own way) counts as the buyer.
 */
export function payerNameVerdict(payerName: string | null | undefined, buyerNames: Array<string | null | undefined>): 'MATCH' | 'MISMATCH' | 'UNKNOWN' {
  const payer = (payerName ?? '').trim();
  const names = buyerNames.map(n => (n ?? '').trim()).filter(n => n.length >= 3);
  if (payer.length < 3 || !names.length) return 'UNKNOWN';
  return names.some(n => nameMatchScore(n, payer) >= NAME_MATCH_AUTO) ? 'MATCH' : 'MISMATCH';
}

/** The buyer says who sent it. Family or their own business: the check is done. Unknown: the money goes back. */
export function answerPayer(issue: PaymentIssue, answer: string): PaymentIssue {
  if (issue.kind !== 'NAME_CHECK') throw new Error('NOT_A_NAME_CHECK');
  if (issue.state !== 'OPEN') throw new Error('ALREADY_ANSWERED');
  if (!PAYER_ANSWERS.includes(answer as PayerAnswer)) throw new Error('INVALID_ANSWER');
  return { ...issue, answer: answer as PayerAnswer, state: answer === 'UNKNOWN' ? 'REFUNDING' : 'RESOLVED' };
}

export function parsePaymentIssue(raw: unknown): PaymentIssue | null {
  let v: any = raw;
  if (typeof v === 'string') { try { v = JSON.parse(v); } catch { return null; } }
  if (!v || typeof v !== 'object') return null;
  if (!['UNDERPAID', 'OVERPAID', 'NAME_CHECK', 'REVERSED'].includes(v.kind)) return null;
  if (!Number.isFinite(Number(v.received)) || !Number.isFinite(Number(v.needed)) || typeof v.at !== 'string') return null;
  return { kind: v.kind, state: ['OPEN', 'RESOLVED', 'REFUNDING'].includes(v.state) ? v.state : 'OPEN', received: Number(v.received),
    needed: Number(v.needed), currency: String(v.currency ?? 'NGN'), chargeId: v.chargeId ?? null, at: v.at, deadline: v.deadline ?? null,
    payerName: typeof v.payerName === 'string' ? v.payerName : null, answer: PAYER_ANSWERS.includes(v.answer) ? v.answer : null };
}

/**
 * What the app is sent about a deal's payment problem, for one of its two people. The seller sees amounts and
 * deadlines but never the name on the buyer's bank account. A top-up can't yet be added to the first transfer
 * (a deal is funded by one charge), so `topUpOpen` is false: the underpaid money goes back and the buyer pays again.
 */
export function paymentIssueView(issue: PaymentIssue | null, viewer: 'BUYER' | 'SELLER', nowMs: number) {
  if (!issue) return { found: false };
  const deadlineMs = issue.deadline ? Date.parse(issue.deadline) : NaN;
  const gap = fundingGap(issue.received, issue.needed);
  return {
    found: true, kind: issue.kind, state: issue.state, viewer, received: issue.received, needed: issue.needed,
    difference: issue.kind === 'REVERSED' ? issue.received : gap.difference, currency: issue.currency, at: issue.at,
    deadline: issue.deadline ?? null, deadlinePassed: Number.isFinite(deadlineMs) && deadlineMs <= nowMs,
    payerName: viewer === 'BUYER' ? issue.payerName ?? null : null, answer: issue.answer ?? null,
    topUpOpen: false, refundWorkingDays: RULES.paymentIssues.overpaidRefundWorkingDays,
  };
}
