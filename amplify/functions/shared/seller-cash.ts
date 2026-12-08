/**
 * The seller's side of getting paid (design page 4, "Get paid"): what is coming and when (Cash-4), and why a payout
 * failed and when Cleer tries again (Edge-Payout-Failed). Pure helpers, tested; growth-action does the reads.
 */

/** Failed sends before the deal's payout is held for staff (process-payouts). */
export const MAX_PAYOUT_ATTEMPTS = 3;
/** A refused transfer is not sent again at once: a bank or rail that is down needs time to come back. */
export const PAYOUT_RETRY_WAIT_MS = [15 * 60_000, 60 * 60_000];
/** How often a seller may ask Cleer to try the same account again after the automatic tries ran out. */
export const SELLER_RETRY_GAP_MS = 6 * 3600_000;

/** The bank's refusal in plain words. Unknown codes say only that the bank refused it. */
const BANK_REASONS: [RegExp, string][] = [
  [/restrict|blocked|frozen|pnd|post.?no.?debit|dormant|inactive/i, 'Account restricted'],
  [/invalid.*account|account.*(not found|invalid)|no such account|unable to (verify|resolve)/i, 'Account number not found'],
  [/closed/i, 'Account closed'],
  [/limit|exceed/i, 'Over the account’s limit'],
  [/timeout|timed out|unavailable|try again|network|service/i, 'The bank did not answer'],
];
export function bankReasonText(raw: unknown): string {
  const s = String(raw ?? '');
  for (const [re, text] of BANK_REASONS) if (re.test(s)) return text;
  return 'The bank refused the transfer';
}

export type PayoutFailure = {
  failed: boolean;
  amount: number | null;
  reason: string | null;
  failedAt: string | null;
  attemptsLeft: number;
  /** When the next automatic try is due; null when the automatic tries are used up or nothing failed. */
  nextTryAt: string | null;
  /** Automatic tries used up: Cleer waits for the seller (another account, or "try again") or for staff. */
  waitingForYou: boolean;
};

/** One deal's payout story from its Payout rows (a single payout, not stages). */
export function payoutFailure(payouts: any[], agreement: { payoutAttemptsBase?: number | null; payoutHold?: boolean | null }, now: number): PayoutFailure {
  const own = payouts.filter(p => !p.milestoneId && !p.payeeId);
  const none: PayoutFailure = { failed: false, amount: null, reason: null, failedAt: null, attemptsLeft: MAX_PAYOUT_ATTEMPTS, nextTryAt: null, waitingForYou: false };
  if (own.some(p => p.status === 'PENDING' || p.status === 'SUCCESSFUL')) return none;
  const failed = own.filter(p => p.status === 'FAILED').sort((a, b) => Date.parse(a.updatedAt ?? a.createdAt) - Date.parse(b.updatedAt ?? b.createdAt));
  const since = failed.length - (agreement.payoutAttemptsBase ?? 0);
  if (!failed.length || since <= 0) return none;
  const last = failed.at(-1);
  const lastAt = Date.parse(last.updatedAt ?? last.createdAt);
  const attemptsLeft = Math.max(0, MAX_PAYOUT_ATTEMPTS - since);
  const nextTryAt = attemptsLeft > 0 && !agreement.payoutHold && Number.isFinite(lastAt)
    ? new Date(Math.max(now, lastAt + PAYOUT_RETRY_WAIT_MS[Math.min(since, PAYOUT_RETRY_WAIT_MS.length) - 1])).toISOString()
    : null;
  return {
    failed: true, amount: Number(last.amount ?? 0) + Number(last.fee ?? 0), reason: bankReasonText(last.failureReason), failedAt: new Date(lastAt).toISOString(),
    attemptsLeft, nextTryAt, waitingForYou: attemptsLeft === 0,
  };
}

/**
 * "Try this account again": only once the automatic tries are used up and the hold is the failed-payout hold (not a
 * name or safety hold), and not more often than every few hours.
 */
export function sellerMayRetry(f: PayoutFailure, agreement: { payoutHold?: boolean | null; payoutHoldReason?: string | null; sellerPayoutRetryAt?: string | null }, now: number): { ok: boolean; why?: 'NOT_FAILED' | 'STILL_TRYING' | 'OTHER_HOLD' | 'TOO_SOON' } {
  if (!f.failed) return { ok: false, why: 'NOT_FAILED' };
  if (!f.waitingForYou) return { ok: false, why: 'STILL_TRYING' };
  if (agreement.payoutHold && agreement.payoutHoldReason !== 'PAYOUT_FAILED') return { ok: false, why: 'OTHER_HOLD' };
  const last = Date.parse(agreement.sellerPayoutRetryAt ?? '');
  if (Number.isFinite(last) && now - last < SELLER_RETRY_GAP_MS) return { ok: false, why: 'TOO_SOON' };
  return { ok: true };
}

export type ComingKind = 'AFTER_CONFIRM' | 'STAGE' | 'AUTO_RELEASE';
export type ComingItem = { id: string; code: string | null; title: string; amount: number; date: string | null; kind: ComingKind; stage: string | null };
const HELD = new Set(['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE']);

/** Lagos calendar day (YYYY-MM-DD) of an instant. */
export const lagosDay = (iso: string) => new Date(Date.parse(iso) + 3600_000).toISOString().slice(0, 10);

/**
 * Money held for this seller, by the day it is expected. A deal's day is when it releases by itself if nobody
 * reports a problem, else the date the two agreed; a staged deal shows its current stage. Disputed deals are left
 * out: their date isn't known.
 */
export function moneyComing(deals: any[], now: number, days = 7): { items: ComingItem[]; nextDaysTotal: number; nextDaysDeals: number } {
  const items: ComingItem[] = [];
  for (const d of deals) {
    if (!HELD.has(d.status)) continue;
    const staged = d.disbursementType === 'MILESTONES' && d.activeMilestoneAmount != null;
    const amount = Number(staged ? d.activeMilestoneAmount : d.amount) || 0;
    if (amount <= 0) continue;
    const when = d.releaseEligibleAt ?? (staged ? d.activeMilestoneExpectedReleaseDate : null) ?? d.expectedReleaseDate ?? null;
    const date = when ? (String(when).length === 10 ? String(when) : lagosDay(String(when))) : null;
    items.push({
      id: d.id, code: d.shortCode ?? null, title: d.description ?? d.title ?? '', amount, date,
      kind: staged ? 'STAGE' : d.releaseEligibleAt ? 'AUTO_RELEASE' : 'AFTER_CONFIRM', stage: staged ? d.activeMilestoneName ?? null : null,
    });
  }
  items.sort((a, b) => (a.date ?? '9999').localeCompare(b.date ?? '9999') || b.amount - a.amount);
  const until = lagosDay(new Date(now + days * 86400_000).toISOString());
  const soon = items.filter(i => i.date != null && i.date <= until);
  return { items, nextDaysTotal: soon.reduce((t, i) => t + i.amount, 0), nextDaysDeals: new Set(soon.map(i => i.id)).size };
}
