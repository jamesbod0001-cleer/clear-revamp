// amplify/functions/shared/funding-check.ts
// Transaction and Agreement rows can be written by clients, so money decisions are made
// against the charge as reported by Flutterwave.

const SUCCESS_STATUSES = new Set(['succeeded', 'successful']);

export interface ProviderCharge {
    id?: string;
    status?: string;
    amount?: number;
    currency?: string;
    reference?: string;
    meta?: Record<string, unknown> | null;
}

export interface FundingAgreement {
    id: string;
    amount: number;
    currency: string;
    initiatorId?: string | null;
    initiatorRole?: string | null;
    senderId?: string | null;
    recipientId?: string | null;
}

export interface FundingTransaction {
    agreementId: string;
    reference: string;
    flutterwaveId: string;
}

export type CheckResult = { ok: true; charge: ProviderCharge } | { ok: false; reason: string };

export function isChargeSuccessful(charge?: ProviderCharge | null): boolean {
    return SUCCESS_STATUSES.has(String(charge?.status ?? '').toLowerCase());
}

/** Bank-transfer charges may not carry meta, so they fall back to the id prefix in the app's reference. */
export function isChargeBoundToAgreement(charge: ProviderCharge, agreementId: string, txReference: string): boolean {
    if (!charge.reference || charge.reference !== txReference) return false;
    const metaId = charge.meta?.cleer_agreement_id;
    if (metaId !== undefined && metaId !== null) return metaId === agreementId;
    const idPart = agreementId.replace(/[^a-zA-Z0-9]/g, '').substring(0, 8);
    return !!idPart && charge.reference.startsWith(idPart);
}

export function evaluateCharge(
    charge: ProviderCharge | null | undefined,
    agreement: Pick<FundingAgreement, 'id' | 'amount' | 'currency'>,
    txReference: string,
    /** What must have been collected. When a deal is being funded this is the deal amount plus the buyer's share of the
     *  payment fee, so a transfer that leaves the fee out never funds it. Checks on deals already funded use the deal amount. */
    mustCover: number = agreement.amount
): CheckResult {
    if (!charge) return { ok: false, reason: 'CHARGE_NOT_FOUND' };
    if (!isChargeSuccessful(charge)) return { ok: false, reason: 'CHARGE_NOT_SUCCESSFUL' };
    if (!isChargeBoundToAgreement(charge, agreement.id, txReference)) return { ok: false, reason: 'CHARGE_NOT_BOUND_TO_AGREEMENT' };
    if (String(charge.currency ?? '').toUpperCase() !== String(agreement.currency ?? '').toUpperCase()) return { ok: false, reason: 'CURRENCY_MISMATCH' };
    if (!Number.isFinite(charge.amount) || !Number.isFinite(agreement.amount) || !(agreement.amount > 0) || !Number.isFinite(mustCover)
        || Math.round((charge.amount as number) * 100) < Math.round(Math.max(agreement.amount, mustCover) * 100)) return { ok: false, reason: 'UNDERPAID' };
    return { ok: true, charge };
}

export function partiesAreDistinct(agreement: FundingAgreement): boolean {
    const sender = agreement.senderId ?? (agreement.initiatorRole === 'SENDER' ? agreement.initiatorId : null);
    const recipient = agreement.recipientId ?? (agreement.initiatorRole === 'RECIPIENT' ? agreement.initiatorId : null);
    return !!sender && !!recipient && sender !== recipient;
}

export interface FundingDeps {
    listSuccessfulTransactions: (agreementId: string) => Promise<FundingTransaction[]>;
    listTransactionsByChargeId: (chargeId: string) => Promise<Array<{ agreementId: string }>>;
    fetchCharge: (chargeId: string) => Promise<ProviderCharge | null>;
    listVirtualAccountCharges: (virtualAccountId: string) => Promise<ProviderCharge[]>;
}

/** Finds a charge that really funded this agreement and isn't claimed by another agreement. */
export async function verifyAgreementFunding(agreement: FundingAgreement, deps: FundingDeps): Promise<CheckResult> {
    const transactions = await deps.listSuccessfulTransactions(agreement.id);
    if (transactions.length === 0) return { ok: false, reason: 'NO_SUCCESSFUL_TRANSACTION' };

    let reason = 'CHARGE_NOT_FOUND';
    for (const tx of transactions) {
        const charges = String(tx.flutterwaveId).startsWith('van_')
            ? await deps.listVirtualAccountCharges(tx.flutterwaveId)
            : [await deps.fetchCharge(tx.flutterwaveId)];
        for (const charge of charges) {
            const result = evaluateCharge(charge, agreement, tx.reference);
            if (!result.ok) { reason = result.reason; continue; }
            const claims = [...await deps.listTransactionsByChargeId(tx.flutterwaveId), ...(charge?.id && charge.id !== tx.flutterwaveId ? await deps.listTransactionsByChargeId(charge.id) : [])];
            if (claims.some((claim) => claim.agreementId !== agreement.id)) { reason = 'CHARGE_REUSED'; continue; }
            return result;
        }
    }
    return { ok: false, reason };
}

export interface PriorPayout { status?: string | null; amount: number; fee?: number | null }

export function committedPayouts(payouts: PriorPayout[]): number {
    return payouts
        .filter((p) => p.status === 'PENDING' || p.status === 'SUCCESSFUL')
        // `fee` is the bank transfer charge taken from that payout: it left the held money with the transfer.
        .reduce((sum, p) => sum + p.amount + Math.max(0, Number(p.fee ?? 0) || 0), 0);
}

export function canPayOut(amount: number, priorPayouts: PriorPayout[], agreementAmount: number, chargedAmount: number): boolean {
    return amount > 0 && committedPayouts(priorPayouts) + amount <= Math.min(agreementAmount, chargedAmount) + 0.001;
}

const NO_REFUND_AFTER = new Set(['RELEASED', 'PROCESSING_RELEASE']);

/** Returns what may still be refunded, or 0 if money has already gone to the seller. */
export function refundableAmount(
    oldStatus: string | null | undefined,
    agreementAmount: number,
    chargedAmount: number,
    priorPayouts: PriorPayout[],
    isMilestoneAgreement: boolean
): number {
    if (oldStatus && NO_REFUND_AFTER.has(oldStatus)) return 0;
    const paid = committedPayouts(priorPayouts);
    if (paid > 0 && !isMilestoneAgreement) return 0;
    return Math.max(0, Math.round((Math.min(agreementAmount, chargedAmount) - paid) * 100) / 100);
}

const NO_FUNDING_AFTER = new Set(['CANCELLED', 'REJECTED', 'RELEASED', 'PROCESSING_RELEASE', 'READY_FOR_RELEASE', 'DISPUTED']);

export function canAcceptFunding(status?: string | null): boolean {
    return !!status && !NO_FUNDING_AFTER.has(status);
}

/** Most that can go back to the buyer: what Flutterwave charged, less anything committed to the seller. */
export function refundCeiling(
    oldStatus: string | null | undefined,
    chargedAmount: number,
    priorPayouts: PriorPayout[],
    isMilestoneAgreement: boolean
): number {
    if (oldStatus && NO_REFUND_AFTER.has(oldStatus)) return 0;
    const paid = committedPayouts(priorPayouts);
    if (paid > 0 && !isMilestoneAgreement) return 0;
    return Math.max(0, Math.round((chargedAmount - paid) * 100) / 100);
}
