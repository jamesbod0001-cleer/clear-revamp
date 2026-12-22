/**
 * "Cleer in numbers": how disputes ended, from Cleer's own decisions. Shares are of decided disputes only (a case
 * dismissed or still open has no outcome). Nothing about any one deal or person is returned.
 */
export type DisputeRow = { decision?: string | null; decidedAt?: string | null; createdAt?: string | null };

export function disputeOutcomes(rows: DisputeRow[], sinceIso?: string) {
  const after = (t?: string | null) => !sinceIso || (typeof t === 'string' && t >= sinceIso);
  const decided = rows.filter(d => !!d.decision && !!d.decidedAt && after(d.decidedAt));
  const n = decided.length;
  const pct = (k: string) => n ? Math.round(decided.filter(d => d.decision === k).length * 100 / n) : null;
  const hours = decided.map(d => (Date.parse(d.decidedAt!) - Date.parse(d.createdAt ?? '')) / 3_600_000)
    .filter(h => Number.isFinite(h) && h >= 0).sort((a, b) => a - b);
  const mid = hours.length >> 1;
  const median = !hours.length ? null : hours.length % 2 ? hours[mid] : (hours[mid - 1] + hours[mid]) / 2;
  return {
    opened: rows.filter(d => after(d.createdAt)).length,
    decided: n,
    buyerPct: pct('REFUND_BUYER'), sellerPct: pct('RELEASE_TO_SELLER'), splitPct: pct('SPLIT'),
    medianDecisionHours: median == null ? null : Math.round(median * 10) / 10,
  };
}
