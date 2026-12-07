import { listAll } from './list-all';
import { RULES } from './rules';

/** The seller's payout account for a checkout they published: their newest destination (all pages, never `limit: 1` before filtering). */
export async function sellerPayoutDestination(client: any, userId: string) {
  const rows = await listAll<any>(nextToken => client.models.PayoutDestination.list({ filter: { userId: { eq: userId } }, nextToken }));
  return rows.filter(r => r.userId === userId).sort((a, b) => String(b.updatedAt ?? b.createdAt ?? '').localeCompare(String(a.updatedAt ?? a.createdAt ?? '')))[0] ?? null;
}

/** A published link or listing is the seller's standing offer, so the buyer's agreement starts accepted with the usual pay window. */
export function preAccepted(nowMs = Date.now()) {
  return { acceptedAt: new Date(nowMs).toISOString(), payBy: new Date(nowMs + RULES.cancellation.payAfterAcceptMs).toISOString() };
}
