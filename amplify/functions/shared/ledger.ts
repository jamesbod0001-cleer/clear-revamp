// Daily money checks. Pure, so the rules can be tested without AWS or Flutterwave.

export interface LedgerRow { status?: string | null; amount: number; createdAt?: string | null; id?: string; reference?: string }

const committed = (rows: LedgerRow[]) => rows.filter((r) => r.status === 'PENDING' || r.status === 'SUCCESSFUL').reduce((sum, r) => sum + r.amount, 0);

/** Money out can never exceed what Flutterwave says came in. */
export function ledgerMismatch(charged: number | null, payouts: LedgerRow[], refunds: LedgerRow[]): string | null {
    const out = committed(payouts) + committed(refunds);
    if (out <= 0.005) return null;
    if (charged === null) return `Money out ${out} with no verified charge`;
    if (out > charged + 0.005) return `Money out ${out} exceeds charge ${charged}`;
    return null;
}

/** Items waiting too long for a provider outcome need a person. */
export function stuckItems<T extends LedgerRow>(rows: T[], nowMs: number, maxAgeMs: number): T[] {
    return rows.filter((r) => r.status === 'PENDING' && !!r.createdAt && nowMs - Date.parse(r.createdAt) > maxAgeMs);
}
