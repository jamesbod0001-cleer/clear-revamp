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
    /** Hosted card checkout (v3): the card that paid. `country` arrives as "NG" or "NIGERIA NG". */
    card?: { country?: string | null } | null;
    /** Direct charges (v4): the payment method that paid, with its card when it was one. */
    payment_method_details?: { card?: { country?: string | null } | null } | null;
}

/**
 * The country that issued the card behind a charge, as a two-letter code, or null when the provider did not say (or it
 * was not a card). Reads the hosted-checkout form (`card.country`) and the direct-charge form
 * (`payment_method_details.card.country`). Null is never treated as foreign.
 */
export function cardCountry(charge?: ProviderCharge | null): string | null {
    const raw = charge?.card?.country ?? charge?.payment_method_details?.card?.country;
    if (typeof raw !== 'string') return null;
    const text = raw.trim().toUpperCase();
    if (/^[A-Z]{2}$/.test(text)) return text;
    if (text === 'NIGERIA' || text === 'NGA') return 'NG';
    // "NIGERIA NG", "UNITED STATES US": the code is the last word.
    const code = /^[A-Z .'()&-]+ ([A-Z]{2})$/.exec(text)?.[1];
    return code ?? null;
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
    mustCover: number = agreement.amount,
    /** What a card issued outside Nigeria must have paid (it costs more to take). Left out, or when the charge does not
     *  say where the card is from, only `mustCover` applies. */
    foreignCardMustCover?: number
): CheckResult {
    if (!charge) return { ok: false, reason: 'CHARGE_NOT_FOUND' };
    if (!isChargeSuccessful(charge)) return { ok: false, reason: 'CHARGE_NOT_SUCCESSFUL' };
    if (!isChargeBoundToAgreement(charge, agreement.id, txReference)) return { ok: false, reason: 'CHARGE_NOT_BOUND_TO_AGREEMENT' };
    if (String(charge.currency ?? '').toUpperCase() !== String(agreement.currency ?? '').toUpperCase()) return { ok: false, reason: 'CURRENCY_MISMATCH' };
    if (!Number.isFinite(charge.amount) || !Number.isFinite(agreement.amount) || !(agreement.amount > 0) || !Number.isFinite(mustCover)
        || Math.round((charge.amount as number) * 100) < Math.round(Math.max(agreement.amount, mustCover) * 100)) return { ok: false, reason: 'UNDERPAID' };
    const country = foreignCardMustCover === undefined ? null : cardCountry(charge);
    if (country && country !== 'NG' && !(Math.round((charge.amount as number) * 100) >= Math.round(foreignCardMustCover! * 100))) return { ok: false, reason: 'FOREIGN_CARD_UNDERPAID' };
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

/**
 * The agreed amounts of the stages that are the seller's: the buyer released them (paid out, being paid, or waiting
 * out the pause before payout) or a payout for them was sent. A payout row holds less than the stage (the seller's
 * fee share and money owed come off first), so the stage's own amount is what leaves the held money.
 */
export function releasedStageTotal(stages: { id: string; amount: number; status?: string | null }[], payouts: (PriorPayout & { milestoneId?: string | null })[]): number {
    const sent = new Set(payouts.filter((p) => p.milestoneId && (p.status === 'PENDING' || p.status === 'SUCCESSFUL')).map((p) => p.milestoneId));
    const total = stages.filter((m) => m.status === 'RELEASED' || m.status === 'PROCESSING_RELEASE' || sent.has(m.id))
        .reduce((sum, m) => sum + (Number(m.amount) || 0), 0);
    return Math.round(total * 100) / 100;
}

/**
 * Most that can go back to the buyer: what Flutterwave charged, less anything committed to the seller. On a staged
 * deal `releasedStages` (releasedStageTotal) is never refunded, even before its payout row exists.
 */
export function refundCeiling(
    oldStatus: string | null | undefined,
    chargedAmount: number,
    priorPayouts: PriorPayout[],
    isMilestoneAgreement: boolean,
    releasedStages = 0
): number {
    if (oldStatus && NO_REFUND_AFTER.has(oldStatus)) return 0;
    const paid = isMilestoneAgreement ? Math.max(committedPayouts(priorPayouts), releasedStages) : committedPayouts(priorPayouts);
    if (paid > 0 && !isMilestoneAgreement) return 0;
    return Math.max(0, Math.round((chargedAmount - paid) * 100) / 100);
}
