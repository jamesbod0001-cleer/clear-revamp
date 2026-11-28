import { RULES, gatewayFeeFor } from './rules';

/** What the 2% gateway fee costs each side, by who agreed to carry it. */
export function feeShares(amount: number, feeBearer?: string | null, feeWaived?: boolean | null): { buyer: number; seller: number } {
    // A fee-free promo means neither side pays: Cleer absorbs the gateway fee.
    if (feeWaived) return { buyer: 0, seller: 0 };
    const fee = gatewayFeeFor(amount);
    if (feeBearer === 'RECIPIENT') return { buyer: 0, seller: fee };
    if (feeBearer === 'SPLIT') {
        const half = Math.round((fee / 2) * 100) / 100;
        return { buyer: half, seller: Math.round((fee - half) * 100) / 100 };
    }
    return { buyer: fee, seller: 0 };
}

/** Fee cashback for one party on a completed deal: their level's rate on the fee they paid. */
export function cashbackFor(level: string | null | undefined, feePaid: number, feeWaived?: boolean | null): number {
    if (feeWaived || feePaid <= 0) return 0;
    const rate = level === 'GOLD' || level === 'PLATINUM' ? RULES.fees.cashback.GOLD : level === 'SILVER' ? RULES.fees.cashback.SILVER : 0;
    return Math.round(feePaid * rate * 100) / 100;
}

/** A milestone is released when the buyer stays silent this long after it was marked ready. */
export function milestoneSilenceOver(milestone: { status?: string | null; updatedAt?: string | null }, nowMs: number): boolean {
    return milestone.status === 'READY_FOR_RELEASE' && !!milestone.updatedAt && nowMs - Date.parse(milestone.updatedAt) >= RULES.inspection.milestoneSilenceMs;
}

/** Cleer promises a decision within this long of the report. */
export function decisionOverdue(dispute: { status?: string | null; createdAt?: string | null }, nowMs: number): boolean {
    return (dispute.status === 'OPEN' || dispute.status === 'UNDER_REVIEW') && !!dispute.createdAt && nowMs - Date.parse(dispute.createdAt) >= RULES.disputes.decisionMs;
}
