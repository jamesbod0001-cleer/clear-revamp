// Rules for client (Cognito) writes, enforced in front of the generated AppSync resolvers.
// This file is bundled into APPSYNC_JS: no classes, throw, try, while or C-style for loops.
// Each rule returns a refusal reason, or null to allow. Lambdas call as IAM and skip these rules.

type Row = Record<string, any>;

/** RULES.minDealAmount, written here because this file cannot import (a test keeps the two equal). */
export const MIN_DEAL_AMOUNT = 1_500;

// Only the transitions the shipped app makes. A row keeping its status always passes.
// DISPUTED is never set by the app: disputeAction opens the case and holds the money in the same step. A status
// written by the app would freeze the money with no case for staff to decide and take away the buyer's cancel options.
const AGREEMENT_TRANSITIONS: Record<string, string[]> = {
    DRAFT: ['AWAITING_FUNDING', 'AWAITING_RECIPIENT', 'CANCELLED', 'REJECTED'],
    AWAITING_FUNDING: ['FUNDED', 'CANCELLED', 'REJECTED'],
    AWAITING_RECIPIENT: ['FUNDED', 'CANCELLED', 'REJECTED'],
    FUNDED: ['IN_PROGRESS'],
    IN_PROGRESS: ['READY_FOR_RELEASE'],
    READY_FOR_RELEASE: ['PROCESSING_RELEASE'],
};

const MILESTONE_TRANSITIONS: Record<string, string[]> = {
    PENDING: ['IN_PROGRESS'],
    IN_PROGRESS: ['READY_FOR_RELEASE'],
    READY_FOR_RELEASE: ['PROCESSING_RELEASE'],
};

const PHYSICAL_CATEGORIES = ['physical_goods', 'PHYSICAL_GOODS'];

// A price proposal and its answer are written only by growth-action (shared/price-proposal.ts).
const PROPOSAL_FIELDS = ['proposedAmount', 'proposedById', 'proposedAt', 'proposalNote', 'priceAgreedAt'];

const LOCKED_AGREEMENT_FIELDS = [
    'amount', 'currency', 'disbursementType', 'initiatorId', 'initiatorRole', 'senderId', 'recipientId',
    'participants', 'recipientAccountNumber', 'recipientBankCode', 'feeBearer', 'category', 'expectedReleaseDate',
    'inspectionWindowSec', 'isPerishable', 'deliveryMethod', 'invitedPhone', 'promoId',
    'storefrontListingId', 'storefrontQuantity', 'bookingStartsAt', 'retainerMonth',
    'goodsDestination', 'serviceLocation', 'trustedPersonDraft', 'orderTerms',
];

// "Shipped" decides who can cancel, so delivery progress can only move forward.
const DELIVERY_ORDER = ['AWAITING_PACKAGING', 'AWAITING_DISPATCH', 'AWAITING_BUYER_ACKNOWLEDGEMENT', 'IN_TRANSIT'];

function deliveryRefusal(input: Row, stored: Row): string | null {
    const before = stored.physicalDeliveryContext?.status ?? null;
    if (before === null || !Object.keys(input).includes('physicalDeliveryContext')) return null;
    const after = input.physicalDeliveryContext?.status ?? null;
    if (after === null || DELIVERY_ORDER.indexOf(after) < DELIVERY_ORDER.indexOf(before)) return 'DELIVERY_CANNOT_GO_BACK';
    return null;
}

// The app sends the whole row and leaves relations null when it didn't load them, so null means
// "unchanged". The app can't redirect money with a null: writing a new value afterwards still fails.
function changedField(input: Row, stored: Row, fields: string[]): string | null {
    for (const field of fields) {
        const next = input[field] ?? null;
        if (next !== null && JSON.stringify(next) !== JSON.stringify(stored[field] ?? null)) return field;
    }
    return null;
}

function transitionRefusal(table: Record<string, string[]>, from: string, to: unknown): string | null {
    if ((to ?? null) === null || to === from) return null;
    const allowed = table[from] ?? [];
    return allowed.includes(to as string) ? null : `ILLEGAL_TRANSITION_${from}_TO_${to}`;
}

export function checkAgreementUpdate(input: Row, stored: Row | null, callerId: string): string | null {
    if (!stored) return 'NOT_FOUND';
    if (Object.keys(input).some(field => field === 'collaboratorPayoutPlan' || field === 'paymentLinkChannel' || field === 'sellerPayoutRetryAt' || field === 'bookingReminderStage' || field === 'bookingNoShowPercent' || field === 'bookingLateCancelAccepted' || field === 'storefrontStockReserved' || field === 'storefrontStockRestoredAt' || field === 'storefrontReservedItems' || PROPOSAL_FIELDS.includes(field))) return 'SERVER_FIELDS_ONLY';
    if (stored.serviceKind === 'RIDER_DELIVERY' && input.status && input.status !== stored.status) return 'USE_RIDER_PAYMENT_FLOW';
    // A delivery top-up follows its item deal; only the server moves it.
    if ((stored.serviceKind === 'DELIVERY_TOPUP' || stored.serviceKind === 'DELIVERY_SELLER') && input.status && input.status !== stored.status) return 'USE_DELIVERY_FLOW';
    if ((stored.storefrontQuantity != null || stored.retainerMonth) && input.status === 'FUNDED' && stored.status !== 'FUNDED') return 'WAIT_FOR_PAYMENT_CONFIRMATION';
    // Locked from the moment a counterparty can see or pay the agreement.
    if (stored.status !== 'DRAFT') {
        const changed = changedField(input, stored, LOCKED_AGREEMENT_FIELDS);
        if (changed) return `LOCKED_FIELD_${changed}`;
    }
    const refusal = transitionRefusal(AGREEMENT_TRANSITIONS, stored.status, input.status) ?? deliveryRefusal(input, stored);
    if (refusal) return refusal;
    // Goods are "ready for release" only once the delivery flow has proof of delivery. Letting the app say so would end
    // the buyer's non-delivery protection for a parcel that never left.
    if (input.status === 'READY_FOR_RELEASE' && stored.status === 'IN_PROGRESS' && (PHYSICAL_CATEGORIES.includes(stored.category) || !!stored.activeShipmentId)) {
        return 'USE_DELIVERY_FLOW';
    }
    if (input.status === 'PROCESSING_RELEASE' && stored.status !== 'PROCESSING_RELEASE' && stored.senderId !== callerId) {
        return 'ONLY_SENDER_CAN_RELEASE';
    }
    return null;
}

export function checkMilestoneUpdate(input: Row, milestone: Row | null, agreement: Row | null, callerId: string): string | null {
    if (!milestone || !agreement) return 'NOT_FOUND';
    if (agreement.status !== 'DRAFT') {
        const changed = changedField(input, milestone, ['amount', 'agreementId', 'participants']);
        if (changed) return `LOCKED_FIELD_${changed}`;
    }
    const refusal = transitionRefusal(MILESTONE_TRANSITIONS, milestone.status, input.status);
    if (refusal) return refusal;
    if (input.status !== milestone.status && ['IN_PROGRESS', 'READY_FOR_RELEASE'].includes(input.status)) {
        if (callerId !== agreement.recipientId) return 'ONLY_SELLER_CAN_MARK_READY';
        if (agreement.status !== 'IN_PROGRESS' || agreement.activeMilestoneId !== milestone.id) return 'MILESTONE_NOT_ACTIVE';
    }
    if (input.status === 'PROCESSING_RELEASE' && milestone.status !== 'PROCESSING_RELEASE' && agreement.senderId !== callerId) {
        return 'ONLY_SENDER_CAN_RELEASE';
    }
    return null;
}

/** Rules that need no stored row. `field` is the GraphQL field being called. */
export function checkStatic(field: string, args: Row, callerId: string): string | null {
    const input = args.input ?? {};
    if (field === 'createAgreement') {
        if (Object.keys(input).some(field => field === 'collaboratorPayoutPlan' || field === 'bookingReminderStage' || field === 'bookingNoShowPercent' || field === 'bookingLateCancelAccepted' || field === 'storefrontStockReserved' || field === 'storefrontStockRestoredAt' || field === 'storefrontReservedItems' || PROPOSAL_FIELDS.includes(field))) return 'SERVER_FIELDS_ONLY';
        if (input.storefrontListingId != null || input.storefrontQuantity != null || input.bookingStartsAt != null || input.retainerMonth != null) return 'SERVER_FIELDS_ONLY';
        if (input.serviceKind || input.deliveryParentAgreementId || input.deliveryShipmentId || input.riderFeeSource || input.deliveryRiderFeeId || input.activeDisputeId || input.pendingDispute) return 'SERVER_FIELDS_ONLY';
        if (input.status !== 'DRAFT') return 'MUST_START_AS_DRAFT';
        if (input.initiatorId !== callerId) return 'INITIATOR_MUST_BE_CALLER';
        // Only the creator is on a new deal; the other side joins by accepting. Naming anyone else would put the
        // deal in their account without their say and reveal their verified name to the creator.
        if (input.senderId != null && input.senderId !== callerId) return 'CREATOR_ONLY_ON_NEW_DEAL';
        if (input.recipientId != null && input.recipientId !== callerId) return 'CREATOR_ONLY_ON_NEW_DEAL';
        if (input.participants != null && !(Array.isArray(input.participants) && input.participants.length === 1 && input.participants[0] === callerId)) return 'CREATOR_ONLY_ON_NEW_DEAL';
        // The smallest deal one person can start with another. Shop orders and payment links are created by the
        // server with their own floor and never pass through here.
        return typeof input.amount === 'number' && input.amount >= MIN_DEAL_AMOUNT ? null : 'AMOUNT_BELOW_MINIMUM';
    }
    if (field === 'createMilestone') return input.status === 'PENDING' ? null : 'MUST_START_AS_PENDING';
    if (field === 'listPayoutDestinations') return args.filter?.userId?.eq === callerId ? null : 'FILTER_BY_OWN_USER_REQUIRED';
    if (field === 'createUser') return input.id === callerId ? null : 'USER_ID_MUST_BE_CALLER';
    // A case is only opened by disputeAction, which holds the money in the same step. A row written by the app
    // would hold nothing and would block the other side's real report.
    if (field === 'createDispute') return 'SERVER_FIELDS_ONLY';
    if (field === 'createRating') return input.raterId === callerId ? 'SERVER_FIELDS_ONLY' : 'RATER_MUST_BE_CALLER';
    if (field === 'createAgreementMessage') return input.senderId === callerId ? null : 'SENDER_MUST_BE_CALLER';
    if (field === 'createPayoutDestination') {
        // The bank's own answer and a staff acceptance of it decide who gets paid: never taken from the app.
        if (['bankResolvedName', 'nameAcceptedName', 'nameAcceptedBy', 'nameAcceptedAt'].some((f) => input[f] != null)) return 'SERVER_FIELDS_ONLY';
        return (input.userId ?? callerId) === callerId ? null : 'OWNER_MUST_BE_CALLER';
    }
    return `CLIENT_WRITE_DENIED_${field}`;
}

/** Fields the app may never change once set. Verified names lock on KYC. */
export function checkUserUpdate(input: Row, stored: Row | null): string | null {
    if (!stored) return 'NOT_FOUND';
    const fields = ['identityId', 'phoneNumber', 'referredByCode', 'flutterwaveCustomerId', 'referralCode'].filter((f) => (stored[f] ?? null) !== null);
    const changed = changedField(input, stored, fields);
    if (changed) return `LOCKED_FIELD_${changed}`;
    const suspensionChange = changedField(input, stored, ['suspendedUntil', 'suspendCategory', 'suspendReason']);
    if (suspensionChange) return `LOCKED_FIELD_${suspensionChange}`;
    if (stored.nameLocked) {
        const name = changedField(input, stored, ['firstName', 'lastName']);
        if (name) return `LOCKED_FIELD_${name}`;
    }
    // Email ownership is proven to Cognito; only syncProfile copies it. The app may clear the flag, never set it,
    // and may not move a verified flag onto a different address (notifications and trust rely on it).
    if (input.isEmailVerified === true && stored.isEmailVerified !== true) return 'SERVER_VERIFIES_EMAIL';
    if (input.email != null && input.email !== (stored.email ?? null) && (input.isEmailVerified ?? stored.isEmailVerified) === true) return 'SERVER_VERIFIES_EMAIL';
    return null;
}
