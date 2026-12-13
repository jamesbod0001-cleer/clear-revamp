import { toKobo } from './money';
// Daily money checks. Pure, so the rules can be tested without AWS or Flutterwave.

export interface LedgerRow { status?: string | null; amount: number; fee?: number | null; createdAt?: string | null; id?: string; reference?: string }

const committed = (rows: LedgerRow[]) => rows.filter((r) => r.status === 'PENDING' || r.status === 'SUCCESSFUL').reduce((sum, r) => sum + toKobo(r.amount), 0);

/** Money out can never exceed what Flutterwave says came in. */
export function ledgerMismatch(charged: number | null, payouts: LedgerRow[], refunds: LedgerRow[]): string | null {
    if ([...payouts, ...refunds].some(r => !Number.isFinite(r.amount) || r.amount < 0) || (charged !== null && (!Number.isFinite(charged) || charged < 0))) return 'Invalid money amount in ledger';
    const out = committed(payouts.map(p => ({ ...p, amount: p.amount + (p.fee ?? 0) }))) + committed(refunds); // whole kobo: no tolerance needed
    if (out <= 0) return null;
    const outNaira = out / 100;
    if (charged === null) return `Money out ${outNaira} with no verified charge`;
    if (out > toKobo(charged)) return `Money out ${outNaira} exceeds charge ${charged}`;
    return null;
}

/** Items waiting too long for a provider outcome need a person. */
export function stuckItems<T extends LedgerRow>(rows: T[], nowMs: number, maxAgeMs: number): T[] {
    return rows.filter((r) => r.status === 'PENDING' && !!r.createdAt && nowMs - Date.parse(r.createdAt) > maxAgeMs);
}
