// Rules for client (Cognito) writes, enforced in front of the generated AppSync resolvers.
// This file is bundled into APPSYNC_JS: no classes, throw, try, while or C-style for loops.
// Each rule returns a refusal reason, or null to allow. Lambdas call as IAM and skip these rules.

type Row = Record<string, any>;

// Only the transitions the shipped app makes. A row keeping its status always passes.
const AGREEMENT_TRANSITIONS: Record<string, string[]> = {
    DRAFT: ['AWAITING_FUNDING', 'AWAITING_RECIPIENT', 'CANCELLED', 'REJECTED'],
    AWAITING_FUNDING: ['FUNDED', 'CANCELLED', 'REJECTED'],
    AWAITING_RECIPIENT: ['FUNDED', 'CANCELLED', 'REJECTED'],
    FUNDED: ['IN_PROGRESS', 'DISPUTED'],
    IN_PROGRESS: ['READY_FOR_RELEASE', 'DISPUTED'],
    READY_FOR_RELEASE: ['PROCESSING_RELEASE', 'DISPUTED'],
    PROCESSING_RELEASE: ['DISPUTED'],
};

const MILESTONE_TRANSITIONS: Record<string, string[]> = {
    PENDING: ['IN_PROGRESS'],
    IN_PROGRESS: ['READY_FOR_RELEASE', 'DISPUTED'],
    READY_FOR_RELEASE: ['PROCESSING_RELEASE', 'DISPUTED'],
    PROCESSING_RELEASE: ['DISPUTED'],
};

const LOCKED_AGREEMENT_FIELDS = [
    'amount', 'currency', 'disbursementType', 'initiatorId', 'initiatorRole', 'senderId', 'recipientId',
    'participants', 'recipientAccountNumber', 'recipientBankCode', 'feeBearer', 'category', 'expectedReleaseDate',
    'inspectionWindowSec', 'isPerishable', 'deliveryMethod', 'invitedPhone', 'promoId',
    'storefrontListingId', 'storefrontQuantity', 'bookingStartsAt', 'retainerMonth',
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
    if (Object.keys(input).some(field => field === 'collaboratorPayoutPlan' || field === 'bookingReminderStage' || field === 'bookingNoShowPercent' || field === 'bookingLateCancelAccepted' || field === 'storefrontStockReserved' || field === 'storefrontStockRestoredAt' || field === 'storefrontReservedItems')) return 'SERVER_FIELDS_ONLY';
    if (stored.serviceKind === 'RIDER_DELIVERY' && input.status && input.status !== stored.status) return 'USE_RIDER_PAYMENT_FLOW';
    if ((stored.storefrontQuantity != null || stored.retainerMonth) && input.status === 'FUNDED' && stored.status !== 'FUNDED') return 'WAIT_FOR_PAYMENT_CONFIRMATION';
    // Locked from the moment a counterparty can see or pay the agreement.
    if (stored.status !== 'DRAFT') {
        const changed = changedField(input, stored, LOCKED_AGREEMENT_FIELDS);
        if (changed) return `LOCKED_FIELD_${changed}`;
    }
    const refusal = transitionRefusal(AGREEMENT_TRANSITIONS, stored.status, input.status) ?? deliveryRefusal(input, stored);
    if (refusal) return refusal;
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
    if (input.status === 'PROCESSING_RELEASE' && milestone.status !== 'PROCESSING_RELEASE' && agreement.senderId !== callerId) {
        return 'ONLY_SENDER_CAN_RELEASE';
    }
    return null;
}

/** Rules that need no stored row. `field` is the GraphQL field being called. */
export function checkStatic(field: string, args: Row, callerId: string): string | null {
    const input = args.input ?? {};
    if (field === 'createAgreement') {
        if (Object.keys(input).some(field => field === 'collaboratorPayoutPlan' || field === 'bookingReminderStage' || field === 'bookingNoShowPercent' || field === 'bookingLateCancelAccepted' || field === 'storefrontStockReserved' || field === 'storefrontStockRestoredAt' || field === 'storefrontReservedItems')) return 'SERVER_FIELDS_ONLY';
        if (input.storefrontListingId != null || input.storefrontQuantity != null || input.bookingStartsAt != null || input.retainerMonth != null) return 'SERVER_FIELDS_ONLY';
        if (input.serviceKind || input.deliveryParentAgreementId || input.deliveryShipmentId || input.activeDisputeId || input.pendingDispute) return 'SERVER_FIELDS_ONLY';
        if (input.status !== 'DRAFT') return 'MUST_START_AS_DRAFT';
        return input.initiatorId === callerId ? null : 'INITIATOR_MUST_BE_CALLER';
    }
    if (field === 'createMilestone') return input.status === 'PENDING' ? null : 'MUST_START_AS_PENDING';
    if (field === 'listPayoutDestinations') return args.filter?.userId?.eq === callerId ? null : 'FILTER_BY_OWN_USER_REQUIRED';
    if (field === 'createUser') return input.id === callerId ? null : 'USER_ID_MUST_BE_CALLER';
    if (field === 'createDispute') {
        if (input.raisedById !== callerId) return 'RAISER_MUST_BE_CALLER';
        return (input.status ?? 'OPEN') === 'OPEN' ? null : 'MUST_START_OPEN';
    }
    if (field === 'createRating') return input.raterId === callerId ? 'SERVER_FIELDS_ONLY' : 'RATER_MUST_BE_CALLER';
    if (field === 'createAgreementMessage') return input.senderId === callerId ? null : 'SENDER_MUST_BE_CALLER';
    if (field === 'createPayoutDestination') return (input.userId ?? callerId) === callerId ? null : 'OWNER_MUST_BE_CALLER';
    return `CLIENT_WRITE_DENIED_${field}`;
}

/** Fields the app may never change once set. Verified names lock on KYC. */
export function checkUserUpdate(input: Row, stored: Row | null): string | null {
    if (!stored) return 'NOT_FOUND';
    const fields = ['identityId', 'phoneNumber', 'referredByCode', 'flutterwaveCustomerId', 'referralCode'].filter((f) => (stored[f] ?? null) !== null);
    const changed = changedField(input, stored, fields);
    if (changed) return `LOCKED_FIELD_${changed}`;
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
