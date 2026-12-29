import { listAll } from './list-all';
import { RULES } from './rules';

/** The newest of a seller's payout accounts: their main one until they choose another. */
export function newestPayout<T extends { updatedAt?: string | null; createdAt?: string | null }>(rows: T[]): T | null {
  const at = (r: T) => String(r.updatedAt ?? r.createdAt ?? '');
  return [...rows].sort((a, b) => at(b).localeCompare(at(a)))[0] ?? null;
}

/**
 * The seller's payout account for a checkout they published (a link, a shop listing, a pay code): the one they chose
 * as their main bank, if it is still saved, and otherwise their newest. A choice holds when another bank is added
 * later, so where those sales are paid never moves quietly. All pages are read, never `limit: 1` before filtering.
 */
export async function sellerPayoutDestination(client: any, userId: string) {
  const rows = (await listAll<any>(nextToken => client.models.PayoutDestination.payoutDestinationsByUser({ userId: userId }, { nextToken }))).filter(r => r.userId === userId);
  // A read outage must not silently switch the destination of money. A genuinely absent choice retains the normal fallback.
  const result = await client.models.MainPayout.get({ id: userId });
  if (result.errors?.length) throw new Error('CHECKOUT_UNAVAILABLE|Could not confirm the seller’s payout account. Please try again.');
  const choice = result.data;
  const chosen = choice ? rows.find(r => r.accountNumber === choice.accountNumber && r.bankCode === choice.bankCode) : null;
  return chosen ?? newestPayout(rows);
}

/** A published link or listing is the seller's standing offer, so the buyer's agreement starts accepted with the usual pay window. */
export function preAccepted(nowMs = Date.now()) {
  return { acceptedAt: new Date(nowMs).toISOString(), payBy: new Date(nowMs + RULES.cancellation.payAfterAcceptMs).toISOString() };
}
