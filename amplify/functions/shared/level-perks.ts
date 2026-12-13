import { RULES, gatewayFeeFor } from './rules';
import type { ProposalRules } from './proposals';

/**
 * What the 2% gateway fee costs each side, by who agreed to carry it.
 * Fee waivers are retired: no new deal gets one. `feeWaived` is only true on a deal that was paid while an old
 * fee-free promo applied (the payment guards take it off any unpaid deal before collecting), so its payout, refund
 * and receipt keep matching what was really collected. Nobody is charged after the fact.
 */
export function feeShares(amount: number, feeBearer?: string | null, feeWaived?: boolean | null): { buyer: number; seller: number } {
    if (feeWaived) return { buyer: 0, seller: 0 };
    const fee = gatewayFeeFor(amount);
    if (feeBearer === 'RECIPIENT') return { buyer: 0, seller: fee };
    if (feeBearer === 'SPLIT') {
        const half = Math.round((fee / 2) * 100) / 100;
        return { buyer: half, seller: Math.round((fee - half) * 100) / 100 };
    }
    return { buyer: fee, seller: 0 };
}

/**
 * What the buyer pays in: the deal amount plus their share of the payment fee, to the kobo. Every way of paying
 * (card, bank transfer, USSD, OPay) collects this, so Cleer never carries the buyer's fee. Collection only happens on
 * an unpaid deal, and a fee waiver never applies to one any more, so the waiver flag is ignored here.
 */
export function collectTotal(a: { amount: number; feeBearer?: string | null; feeWaived?: boolean | null }, rules: ProposalRules = RULES.proposals): number {
    // With the Fee-2 proposal on, the payment guard (shared/proposals.ts settleFeeOffer) sets the waiver for a buyer's
    // free deal just before collecting, so it is honoured here. Off, a waiver on an unpaid deal never counts.
    const waived = rules.firstDealsFree.on ? a.feeWaived : false;
    return Math.round((Number(a.amount) + feeShares(Number(a.amount), a.feeBearer, waived).buyer) * 100) / 100;
}

/**
 * What a card issued outside Nigeria costs above the normal payment fee, to the kobo. Whoever carries the normal fee,
 * the buyer pays all of this: they chose the card. One figure for the checkout that asks for it and the check that
 * a payment covered it.
 */
export function foreignCardExtra(amount: number): number {
    return Math.max(0, Math.round((Number(amount) * RULES.fees.internationalCardRate - gatewayFeeFor(Number(amount))) * 100) / 100);
}

/** What the buyer pays in with a card issued outside Nigeria: the normal buyer total plus the foreign card extra. */
export function foreignCardTotal(a: { amount: number; feeBearer?: string | null; feeWaived?: boolean | null }): number {
    return Math.round((collectTotal(a) + foreignCardExtra(Number(a.amount))) * 100) / 100;
}

/**
 * What a payment must reach to fund this deal. An unpaid deal needs the full buyer total (amount plus the buyer's fee
 * share); a deal that was already funded is checked against its amount only, so older deals keep verifying.
 */
export function fundingTarget(a: { amount: number; status?: string | null; feeBearer?: string | null }): number {
    return ['DRAFT', 'AWAITING_RECIPIENT', 'AWAITING_FUNDING'].includes(String(a.status ?? '')) ? collectTotal(a) : Number(a.amount);
}

/**
 * What a payment from a card issued outside Nigeria must reach to fund this deal. Only an unpaid deal is held to the
 * higher total; a deal already funded keeps verifying exactly as `fundingTarget` says.
 */
export function foreignCardFundingTarget(a: { amount: number; status?: string | null; feeBearer?: string | null }): number {
    return ['DRAFT', 'AWAITING_RECIPIENT', 'AWAITING_FUNDING'].includes(String(a.status ?? '')) ? foreignCardTotal(a) : fundingTarget(a);
}

/** Deals not yet paid for. A waiver left on one of these from a retired promo no longer applies. */
const UNPAID = ['DRAFT', 'AWAITING_RECIPIENT', 'AWAITING_FUNDING'];

/**
 * Whether a fee waiver still stands on this deal: only when it was paid while the waiver applied. Used for what the
 * app is shown, so an unpaid deal carrying an old waiver shows the fee it will be charged.
 */
export function waiverStands(a: { feeWaived?: boolean | null; status?: string | null; fundedAt?: string | null }): boolean {
    if (!a.feeWaived) return false;
    return !!a.fundedAt || !UNPAID.includes(String(a.status ?? ''));
}

/** Fee cashback for one party on a completed deal: their level's rate on the fee they paid. */
export function cashbackFor(level: string | null | undefined, feePaid: number, feeWaived?: boolean | null): number {
    if (feeWaived || feePaid <= 0) return 0;
    const rate = level === 'GOLD' || level === 'PLATINUM' ? RULES.fees.cashback.GOLD : level === 'SILVER' ? RULES.fees.cashback.SILVER : 0;
    return Math.round(feePaid * rate * 100) / 100;
}

/**
 * A milestone is released when the buyer stays silent this long after it was marked ready. One that was only moved on
 * by its date (the retired daily fast-forward) never counts: nobody said the work was done.
 */
export function milestoneSilenceOver(milestone: { status?: string | null; updatedAt?: string | null; lastUpdatedBy?: string | null }, nowMs: number, fundedAt?: string | null): boolean {
    if (milestone.lastUpdatedBy === 'SYSTEM_DEADLINE_SWEEPER') return false;
    if (milestone.status !== 'READY_FOR_RELEASE' || !milestone.updatedAt) return false;
    // The buyer's 72 hours start when they could first see the stage as done: never before the deal was paid.
    const since = Math.max(Date.parse(milestone.updatedAt), fundedAt ? Date.parse(fundedAt) || 0 : 0);
    return nowMs - since >= RULES.inspection.milestoneSilenceMs;
}

/** Cleer promises a decision within this long of the report. */
export function decisionOverdue(dispute: { status?: string | null; createdAt?: string | null }, nowMs: number): boolean {
    return (dispute.status === 'OPEN' || dispute.status === 'UNDER_REVIEW') && !!dispute.createdAt && nowMs - Date.parse(dispute.createdAt) >= RULES.disputes.decisionMs;
}
