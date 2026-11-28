import { createActivityRecord } from '../shared/activity.utils';
import { updateAgreementIf } from '../shared/conditional-update';
import { milestoneSilenceOver } from '../shared/level-perks';
import { listAll } from '../shared/list-all';
import { holdRelease } from '../shared/dispute-holds';

/**
 * v5 — call from evaluate-deadlines handler (add `await runAutoRelease(client)` before the final log line)
 * and schedule evaluate-deadlines hourly instead of daily (see backend.ts).
 *
 * Rules:
 *  - READY_FOR_RELEASE + releaseEligibleAt passed + not blocked + strong proof (buyer confirmed OR handover code confirmed)
 *      → PROCESSING_RELEASE (process-payouts picks it up).
 *  - Weak proof only (courier POD, bus waybill without buyer at-park/confirm, meetup without code) and buyer silent
 *      → block + SILENT_BUYER exception for admin review of the proof chain.
 *  - autoReleaseBlocked (issue reported / late claim / courier failed) → never auto-release.
 */
/** Milestones: buyer silent for 72h after the seller marked one ready → it releases, unless the deal is in dispute or on hold. */
export async function runMilestoneSilence(client: any) {
  const nowMs = Date.now(), now = new Date(nowMs).toISOString();
  const ready = await listAll<any>((nextToken) => client.models.Milestone.milestonesByStatus({ status: 'READY_FOR_RELEASE' }, { nextToken }));
  for (const m of ready) {
    if (!milestoneSilenceOver(m, nowMs)) continue;
    const { data: a } = await client.models.Agreement.get({ id: m.agreementId });
    if (!a || a.status !== 'IN_PROGRESS' || a.autoReleaseBlocked || a.payoutHold) continue;
    // Conditional: a dispute or release that landed meanwhile must not be overwritten.
    const moved = await client.graphql({ query: `mutation SilentMilestone($input: UpdateMilestoneInput!, $condition: ModelMilestoneConditionInput) { updateMilestone(input: $input, condition: $condition) { id } }`,
      variables: { input: { id: m.id, status: 'PROCESSING_RELEASE', releaseEligibleAt: now, lastUpdatedBy: 'AUTO_RELEASE' }, condition: { status: { eq: 'READY_FOR_RELEASE' } } } }).catch(() => null);
    if (!moved || moved.errors?.length || !moved.data?.updateMilestone) continue;
    if (a.senderId) await createActivityRecord(client, a.senderId, 'PAYMENT', 'Milestone released', `“${m.name}” was released: no response in 72 hours.`, a.id);
    if (a.recipientId) await createActivityRecord(client, a.recipientId, 'PAYMENT', 'Milestone released', `The buyer didn’t respond in 72 hours, so “${m.name}” is on its way to you.`, a.id);
  }
}

export async function runAutoRelease(client: any) {
  const now = new Date().toISOString();
  const due = await listAll<any>((nextToken) => client.models.Agreement.agreementsByStatus({ status: 'READY_FOR_RELEASE' }, { limit: 500, nextToken }));
  for (const a of due) {
    if (!a.releaseEligibleAt || a.releaseEligibleAt > now || a.autoReleaseBlocked || a.payoutHold) continue;
    const release = () => updateAgreementIf(client, {
      id: a.id, status: 'PROCESSING_RELEASE', releaseEligibleAt: now, lastUpdatedBy: 'AUTO_RELEASE',
    }, { and: [
      { status: { eq: 'READY_FOR_RELEASE' } },
      { releaseEligibleAt: { eq: a.releaseEligibleAt } },
      { or: [{ autoReleaseBlocked: { attributeExists: false } }, { autoReleaseBlocked: { ne: true } }] },
      { or: [{ payoutHold: { attributeExists: false } }, { payoutHold: { ne: true } }] },
    ] });
    if (!a.activeShipmentId) {
      // Services / digital: existing behaviour.
      await release();
      continue;
    }
    // All pages: frequent rider GPS updates can push the buyer's confirmation past the first page.
    const events = await listAll<any>(nextToken => client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: a.activeShipmentId }, { nextToken }));
    const strong = events.some((e: any) => e.type === 'BUYER_CONFIRMED' || e.type === 'CODE_CONFIRMED');
    if (strong) {
      const moved = await release();
      if (moved && a.senderId) await createActivityRecord(client, a.senderId, 'PAYMENT', 'Funds released', 'The release window ended with no problem reported.', a.id);
    } else {
      await holdRelease(client, a, 'SILENT_BUYER_WEAK_PROOF', 'AUTO_RELEASE');
      await client.models.ExceptionCase.create({ id: `SILENT-BUYER-${a.id}-${a.activeShipmentId}`, kind: 'SILENT_BUYER', severity: 'MEDIUM', status: 'OPEN', agreementId: a.id, userId: a.senderId,
        summary: 'Release window ended; buyer silent and no handover code / confirmation on file',
        suggestedAction: 'Review proof chain (photos, GPS, waybill, courier POD). Call buyer. Release if proof is consistent.', createdAt: now });
    }
  }
}

/** A dispute raised after delivery was confirmed / window passed is a late claim → needs seller packing proof. */
export const isLateClaim = (a: any, shipment: any) =>
  !!shipment && (shipment.status === 'CONFIRMED' || (a.releaseEligibleAt && a.releaseEligibleAt < new Date().toISOString()));
