import { canTransition } from './agreement-state';
import { updateAgreementIf } from './conditional-update';

/**
 * The release-hold fields to write when a dispute ends. Never clears a risk/admin hold merely because a dispute ended.
 * - Hold placed by this dispute: put back whatever hold existed before it.
 * - Hold from a dispute opened before prior-hold tracking (reason DISPUTE / LATE_CLAIM): the prior hold is unknown, so require review.
 * - Any other reason means someone else placed a hold during the dispute: leave it.
 */
export function restoredDisputeHold(a: any, d: any): Record<string, unknown> {
  if (['DISPUTE', 'LATE_CLAIM'].includes(a.autoReleaseBlockReason)) return { autoReleaseBlocked: true, autoReleaseBlockReason: 'DISPUTE_HOLD_REVIEW' };
  if (a.autoReleaseBlockReason !== `DISPUTE:${d.id}`) return {};
  if (typeof d.priorReleaseBlocked !== 'boolean') return { autoReleaseBlocked: true, autoReleaseBlockReason: 'DISPUTE_HOLD_REVIEW' };
  return { autoReleaseBlocked: d.priorReleaseBlocked, autoReleaseBlockReason: d.priorReleaseBlockReason ?? null };
}

/**
 * Places a release hold without replacing one that is already there: overwriting a risk/admin reason would let
 * whoever later clears this report also clear the unrelated hold.
 */
export async function holdRelease(client: any, a: any, reason: string, actor: string) {
  if (a.autoReleaseBlocked === true) return;
  const ok = await updateAgreementIf(client, { id: a.id, autoReleaseBlocked: true, autoReleaseBlockReason: reason, lastUpdatedBy: actor },
    { or: [{ autoReleaseBlocked: { attributeExists: false } }, { autoReleaseBlocked: { ne: true } }] }); // missing, false or a stored NULL
  if (!ok) {
    const latest = (await client.models.Agreement.get({ id: a.id })).data;
    if (latest?.autoReleaseBlocked !== true) throw new Error('CHANGED|This agreement just changed. Pull to refresh.');
  }
}

/** A concurrently added hold must win over a stale dispute decision/withdrawal snapshot. */
export async function moveAfterDispute(client: any, a: any, status: string, fields: any, actor: string) {
  if (!canTransition(a.status, status)) return false;
  const same = (field: string, value: any) => value == null ? { or: [{[field]:{attributeExists:false}}, {[field]:{eq:null}}] } : {[field]:{eq:value}};
  return updateAgreementIf(client, {id:a.id,status,lastUpdatedBy:actor,...fields}, {and:[
    {status:{eq:a.status}}, same('autoReleaseBlocked',a.autoReleaseBlocked), same('autoReleaseBlockReason',a.autoReleaseBlockReason),
  ]});
}
