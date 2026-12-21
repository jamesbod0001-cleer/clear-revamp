/**
 * What the two parties of a dispute see of the staff member reviewing it: first name and last initial ("Funmi A."),
 * never the full name or the staff id. The full name stays on Dispute.assigneeName, which only staff can read.
 */
export function reviewerShortName(full: unknown): string | null {
  const parts = String(full ?? '').trim().split(/\s+/).filter(Boolean);
  if (!parts.length) return null;
  const first = parts[0].slice(0, 30);
  const last = parts.length > 1 ? parts[parts.length - 1] : '';
  const initial = last ? last[0].toUpperCase() : '';
  return initial ? `${first} ${initial}.` : first;
}

/** A dispute as one of its parties may receive it from a function: the staff id and full name swapped for the short name. */
export function disputeForParty<T extends Record<string, any>>(d: T): Omit<T, 'assigneeId' | 'assigneeName'> & { reviewerName: string | null } {
  const { assigneeId: _id, assigneeName, ...rest } = d;
  return { ...rest, reviewerName: reviewerShortName(assigneeName) };
}
