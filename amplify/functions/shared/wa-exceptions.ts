/**
 * WhatsApp sales exceptions (admin console › WhatsApp sales › Exceptions): the open problem cases on deals that were
 * made or paid in WhatsApp chat, or that were reported from the chat. Nothing here is decided by AI: staff choose, and
 * a money decision always needs a second admin (admin-action `waCase.decide`, DUAL_APPROVAL).
 */
export type WaCase = { id: string; kind: string; severity?: string | null; status?: string | null; agreementId?: string | null; userId?: string | null;
  summary?: string | null; suggestedAction?: string | null; assigneeId?: string | null; createdAt?: string | null };

/** The team that owns each kind of case. */
const OWNER: Record<string, string> = {
  PAYOUT_FAILED: 'Finance', CHARGEBACK: 'Finance', NAME_MISMATCH: 'Finance', FEE_RECOVERY: 'Finance', CANCEL_REVIEW: 'Finance',
  LATE_CLAIM: 'Disputes', RETURN_REVIEW: 'Disputes', UNAUTHORISED_CANCEL: 'Disputes', USER_REPORT: 'Disputes', SILENT_BUYER: 'Disputes',
  COURIER_LOST: 'Deliveries', DELIVERY_BOOKING: 'Deliveries', COURIER_WALLET_LOW: 'Deliveries',
  SUSPICIOUS_LINK: 'Risk', DUPLICATE_ACCOUNT: 'Risk', LIMIT_BREACH: 'Risk', ACCOUNT_TAKEOVER: 'Risk', IDENTITY_LIVENESS_FAILED: 'Risk', INSIDER_RISK: 'Risk',
};
export const ownerOf = (kind: unknown) => OWNER[String(kind)] ?? 'Support';

/** The response target the console shows: a high-severity case should have someone on it within an hour. */
export const HIGH_TARGET_MS = 60 * 60_000;
const SEV: Record<string, number> = { HIGH: 3, MEDIUM: 2, LOW: 1 };

/** A case belongs to WhatsApp selling when it was filed from the chat or its deal came through WhatsApp. */
export const isWhatsAppCase = (c: WaCase, waDeals: Set<string>) =>
  String(c.id).startsWith('WHATSAPP-') || (!!c.agreementId && waDeals.has(c.agreementId));

/** Open and in-progress WhatsApp cases: most severe first, then oldest first, with their owner, age and target. */
export function waQueue(cases: WaCase[], waDeals: Set<string>, now = Date.now()) {
  return cases
    .filter(c => c.status !== 'RESOLVED' && isWhatsAppCase(c, waDeals))
    .map(c => {
      const ageMs = Math.max(0, now - (Date.parse(String(c.createdAt ?? '')) || now));
      const high = c.severity === 'HIGH';
      return { id: c.id, kind: c.kind, severity: c.severity ?? 'LOW', status: c.status, agreementId: c.agreementId ?? null, summary: c.summary ?? '',
        owner: ownerOf(c.kind), taken: !!c.assigneeId, ageMinutes: Math.floor(ageMs / 60_000), createdAt: c.createdAt ?? null,
        // Only a high case has a stated target; it counts as late until someone takes it.
        late: high && !c.assigneeId && c.status === 'OPEN' && ageMs > HIGH_TARGET_MS };
    })
    .sort((a, b) => (SEV[b.severity] ?? 0) - (SEV[a.severity] ?? 0) || String(a.createdAt).localeCompare(String(b.createdAt)));
}

export type Decision = 'REFUND_BUYER' | 'RELEASE_TO_SELLER' | 'SPLIT';
export type DecisionOption = { decision: Decision; action: 'dispute.decide' | 'refund.issue' | 'release.unblock'; label: string };

const REFUNDABLE = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'];

/**
 * The money decisions the deal's current state allows, each carried out by the console's existing action:
 * with an open dispute every outcome is a dispute decision (a split is a share of the held money, 10–90% to the
 * seller, as for any dispute); without one, a refund or lifting a hold so the payment is released.
 */
export function decisionsFor(agreement: any, dispute: any | null): DecisionOption[] {
  if (!agreement) return [];
  if (dispute && dispute.status !== 'RESOLVED' && agreement.activeDisputeId === dispute.id) return [
    { decision: 'REFUND_BUYER', action: 'dispute.decide', label: 'Full refund to buyer' },
    { decision: 'RELEASE_TO_SELLER', action: 'dispute.decide', label: 'Release to seller' },
    { decision: 'SPLIT', action: 'dispute.decide', label: 'Split the money' },
  ];
  if (agreement.activeDisputeId || agreement.pendingDispute || agreement.status === 'DISPUTED') return [];
  const out: DecisionOption[] = [];
  if (REFUNDABLE.includes(agreement.status)) out.push({ decision: 'REFUND_BUYER', action: 'refund.issue', label: 'Full refund to buyer' });
  const openReview = agreement.cancelRequestStatus === 'REVIEW' || agreement.cancelRequestStatus === 'PENDING';
  if (agreement.autoReleaseBlocked && REFUNDABLE.includes(agreement.status) && !openReview) out.push({ decision: 'RELEASE_TO_SELLER', action: 'release.unblock', label: 'Release to seller' });
  return out;
}

/** The inner request a `waCase.decide` runs, checked against what the deal allows now. Throws CODE|message. */
export function innerDecision(p: any, agreement: any, dispute: any | null): { action: DecisionOption['action']; payload: Record<string, unknown> } {
  const option = decisionsFor(agreement, dispute).find(o => o.decision === p.decision);
  if (!option) throw new Error('NOT_AVAILABLE|That decision is not possible on this deal now. Reload the case.');
  if (option.action === 'dispute.decide') {
    if (p.disputeId !== dispute.id) throw new Error('CHANGED|The dispute on this deal changed. Reload the case.');
    const split = Number(p.splitPercentToSeller);
    if (option.decision === 'SPLIT' && !(Number.isInteger(split) && split >= 10 && split <= 90)) throw new Error('INVALID|Choose the seller’s share: 10% to 90%.');
    return { action: 'dispute.decide', payload: { disputeId: dispute.id, decision: option.decision, ...(option.decision === 'SPLIT' ? { splitPercentToSeller: split } : {}),
      publicNote: 'Cleer reviewed this order and made a decision. Open the deal to see it.' } };
  }
  if (option.action === 'refund.issue') return { action: 'refund.issue', payload: { agreementId: agreement.id } };
  return { action: 'release.unblock', payload: { agreementId: agreement.id } };
}

const STEP: Record<string, string> = {
  AWAITING_RECIPIENT: 'Deal made', FUNDED: 'Paid and held by Cleer', IN_PROGRESS: 'Being delivered', READY_FOR_RELEASE: 'Delivered, ready to pay the seller',
  PROCESSING_RELEASE: 'Paying the seller', RELEASED: 'Seller paid', DISPUTED: 'Problem reported', CANCELLED: 'Cancelled', REJECTED: 'Declined',
};
/** What happened on the deal, in order, from its status history. Words only: no amounts, names or messages. */
export function timeline(history: any[]) {
  return [...history].sort((a, b) => String(a.createdAt).localeCompare(String(b.createdAt)))
    .filter(h => h.newStatus && !/shipment|delivery/i.test(String(h.entityType ?? '')))
    .map(h => ({ at: h.createdAt ?? null, step: STEP[String(h.newStatus)] ?? String(h.newStatus).replace(/_/g, ' ').toLowerCase() }))
    .slice(-12);
}
