/**
 * Who answers the next in-app customer message.
 *
 * A person owns the conversation only while they are actively replying. If staff haven't replied for
 * HUMAN_ACTIVE_MS, Ava answers (and the conversation stays in the staff queue), so a customer is never left
 * without a reply because nobody resolved a thread. Older HUMAN threads without a recorded reply time count as idle.
 */
export const HUMAN_ACTIVE_MS = 30 * 60_000;

export type SupportResponder = 'AVA' | 'STAFF';

export function supportResponder(thread: { status?: string | null; lastHumanReplyAt?: string | null }, nowMs = Date.now()): SupportResponder {
  if (thread.status !== 'HUMAN' || !thread.lastHumanReplyAt) return 'AVA';
  const at = Date.parse(thread.lastHumanReplyAt);
  return Number.isFinite(at) && nowMs - at < HUMAN_ACTIVE_MS ? 'STAFF' : 'AVA';
}

/** Status after Ava answers: a human request stays queued for staff; a resolved thread reopens with Ava. */
export function statusAfterAva(status: string | null | undefined): 'AI' | 'WAITING_HUMAN' {
  return status === 'WAITING_HUMAN' || status === 'HUMAN' ? 'WAITING_HUMAN' : 'AI';
}

/** Context Ava gets while a person has been asked to join, so she helps without contradicting the handover. */
export function handoverContext(status: string | null | undefined): string {
  return status === 'WAITING_HUMAN' || status === 'HUMAN'
    ? 'Support status: a Cleer team member has been asked to join and will reply in this chat. Keep helping meanwhile, say a person will also follow up, and never promise a reply time. Do not call handoff_to_human again.'
    : '';
}
