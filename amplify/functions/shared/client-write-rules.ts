import { RULES } from './rules';
// What the app may ask for. The gateway only ever writes the fields named here.

type Row = Record<string, any>;

const TRANSACTION_CREATE_FIELDS = ['id', 'paymentMethodType', 'reference', 'flutterwaveId', 'amount', 'currency', 'cleerFee', 'gatewayFee', 'flutterwavePaymentMethodId', 'agreementId'];
const MILESTONE_CREATE_FIELDS = ['id', 'order', 'name', 'amount', 'currency', 'expectedReleaseDate', 'agreementId'];

const pick = (input: Row, fields: string[]) => Object.fromEntries(fields.filter((f) => input[f] !== undefined && input[f] !== null).map((f) => [f, input[f]]));

export const transactionCreateInput = (input: Row, callerId: string): Row => ({ ...pick(input, TRANSACTION_CREATE_FIELDS), status: 'PENDING', owner: callerId, lastUpdatedBy: callerId });

export const milestoneCreateInput = (input: Row, participants: string[]): Row => ({ ...pick(input, MILESTONE_CREATE_FIELDS), status: 'PENDING', participants });

const FUNDING_CLAIMS = ['FUNDED', 'IN_PROGRESS'];
const AWAITING_PAYMENT = ['DRAFT', 'AWAITING_RECIPIENT', 'AWAITING_FUNDING'];

/** The app's "payment went through" is only a claim until Flutterwave confirms it. */
export const needsVerifiedFunding = (from: string, to: unknown) => FUNDING_CLAIMS.includes(to as string) && AWAITING_PAYMENT.includes(from);

/** Only the seller packs and dispatches. */
export function deliveryRoleRefusal(input: Row, stored: Row, callerIsSeller: boolean): string | null {
    const next = input.physicalDeliveryContext?.status;
    if ((next === 'AWAITING_DISPATCH' || next === 'AWAITING_BUYER_ACKNOWLEDGEMENT') && next !== stored.physicalDeliveryContext?.status && !callerIsSeller) return 'ONLY_SELLER_CAN_DISPATCH';
    return null;
}

const RELEASE_COOL_OFF_MS = RULES.release.coolOffMs;

/**
 * Fields written for an agreement update. Release time is the server's, never the phone's clock. `coolOffMs` is how
 * long the buyer's release waits; the release path passes a longer one after a password reset (password-reset-guard.ts).
 */
export function agreementPatch(input: Row, stored: Row, nowMs: number, coolOffMs = RELEASE_COOL_OFF_MS, floorMs = RELEASE_COOL_OFF_MS): Row {
    const patch: Row = {};
    if (input.physicalDeliveryContext) patch.physicalDeliveryContext = input.physicalDeliveryContext;
    // `floorMs` is the least the release may wait. Only the release path lowers it, and only for a deal whose delivery
    // was confirmed with the buyer's handover code (RULES.release.coolOffCodeMs).
    if (input.status === 'PROCESSING_RELEASE' && stored.status !== 'PROCESSING_RELEASE') patch.releaseEligibleAt = new Date(nowMs + Math.max(coolOffMs, floorMs)).toISOString();
    return patch;
}

export function milestonePatch(input: Row, stored: Row, nowMs: number, coolOffMs = RELEASE_COOL_OFF_MS): Row {
    const patch: Row = {};
    if (input.status === 'PROCESSING_RELEASE' && stored.status !== 'PROCESSING_RELEASE') patch.releaseEligibleAt = new Date(nowMs + Math.max(coolOffMs, RELEASE_COOL_OFF_MS)).toISOString();
    return patch;
}

/** Client may give up on a pending payment. Success comes only from Flutterwave. */
export function transactionUpdateRefusal(to: unknown, stored: Row, callerId: string): string | null {
    if (stored.owner !== callerId) return 'NOT_FOUND';
    if (to === undefined || to === null || to === stored.status) return null;
    if (stored.status !== 'PENDING') return 'ALREADY_SETTLED';
    return to === 'FAILED' || to === 'CANCELLED' || to === 'SUCCESSFUL' ? null : 'ILLEGAL_STATUS';
}
