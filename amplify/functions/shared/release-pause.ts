import { RULES } from './rules';
import { listPayouts } from './funding-deps';

/**
 * Edge-Del-Late: every release waits RULES.release.coolOffMs before the payout is sent, the buyer's own release and
 * an automatic one alike. Until RULES.release.reportCutoffMs before the payout is due, the buyer can still report a
 * problem, which holds the money as any dispute does. The cut-off keeps a report from ever racing the payout: the
 * payout run only sends once releaseEligibleAt has passed.
 *
 * Deals paid in stages are left out: their pause is on each milestone, not on the deal.
 */
export function releasePauseOpen(a: { status?: string | null; releaseEligibleAt?: string | null; disbursementType?: string | null }, nowMs: number) {
  if (a.status !== 'PROCESSING_RELEASE' || a.disbursementType === 'MILESTONES') return false;
  const due = Date.parse(a.releaseEligibleAt ?? '');
  return Number.isFinite(due) && due - nowMs > RULES.release.reportCutoffMs;
}

/** True once any payout for the deal itself has been sent or is being sent: then nothing can be pulled back. */
export async function payoutStarted(client: any, agreementId: string) {
  const payouts = await listPayouts(client, agreementId);
  return payouts.some((p: any) => !p.milestoneId && ['PENDING', 'SUCCESSFUL'].includes(p.status));
}
