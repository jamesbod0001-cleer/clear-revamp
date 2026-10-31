import { updateAgreementIfStatus } from './conditional-update';

// Legal status changes for server code. Client writes have their own, narrower list in write-guard-rules.ts.
const TRANSITIONS: Record<string, string[]> = {
    DRAFT: ['AWAITING_FUNDING', 'AWAITING_RECIPIENT', 'FUNDED', 'CANCELLED', 'REJECTED'],
    AWAITING_RECIPIENT: ['AWAITING_FUNDING', 'FUNDED', 'CANCELLED', 'REJECTED'],
    AWAITING_FUNDING: ['FUNDED', 'CANCELLED', 'REJECTED'],
    FUNDED: ['IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'DISPUTED', 'CANCELLED'],
    IN_PROGRESS: ['READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'DISPUTED', 'CANCELLED'],
    READY_FOR_RELEASE: ['PROCESSING_RELEASE', 'DISPUTED', 'CANCELLED'],
    PROCESSING_RELEASE: ['RELEASED', 'DISPUTED'],
    // A dispute ends in a decision, or goes back to where it was when withdrawn.
    DISPUTED: ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'CANCELLED'],
};

export function canTransition(from: string | null | undefined, to: string): boolean {
    if (!from) return false;
    return from === to || (TRANSITIONS[from] ?? []).includes(to);
}

/**
 * The one way server code changes an agreement's status. Fails if the move is illegal, or if the stored
 * status is no longer `agreement.status` (a dispute or cancel got there first).
 */
export async function moveAgreement(client: any, agreement: { id: string; status?: string | null }, to: string, fields: Record<string, unknown>, actor: string): Promise<boolean> {
    if (!canTransition(agreement.status, to)) return false;
    return updateAgreementIfStatus(client, { id: agreement.id, status: to, lastUpdatedBy: actor, ...fields }, agreement.status as string);
}
