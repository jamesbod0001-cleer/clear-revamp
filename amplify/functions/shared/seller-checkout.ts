import { listAll } from './list-all';
import { RULES } from './rules';

/**
 * Which of a seller's payout accounts is their main one: the one they last chose (`mainSince`), and if they have
 * never chosen, the newest. A chosen account always beats an unchosen one, so adding another bank later does not
 * quietly move where link and shop sales are paid.
 */
export function mainPayoutOf<T extends { mainSince?: string | null; updatedAt?: string | null; createdAt?: string | null }>(rows: T[]): T | null {
  const newest = (r: T) => String(r.updatedAt ?? r.createdAt ?? '');
  return [...rows].sort((a, b) => String(b.mainSince ?? '').localeCompare(String(a.mainSince ?? '')) || newest(b).localeCompare(newest(a)))[0] ?? null;
}

/** The seller's payout account for a checkout they published: their main one (all pages, never `limit: 1` before filtering). */
export async function sellerPayoutDestination(client: any, userId: string) {
  const rows = await listAll<any>(nextToken => client.models.PayoutDestination.list({ filter: { userId: { eq: userId } }, nextToken }));
  return mainPayoutOf(rows.filter(r => r.userId === userId));
}

/** A published link or listing is the seller's standing offer, so the buyer's agreement starts accepted with the usual pay window. */
export function preAccepted(nowMs = Date.now()) {
  return { acceptedAt: new Date(nowMs).toISOString(), payBy: new Date(nowMs + RULES.cancellation.payAfterAcceptMs).toISOString() };
}
