import { RULES, releaseWaitMs } from '../shared/rules';
import { pausedDeadline, dealStates } from '../shared/non-delivery-days';
import { nonDeliveryDays } from '../shared/cancel';
import { createActivityRecord } from '../shared/activity.utils';
import { updateAgreementIf } from '../shared/conditional-update';
import { milestoneSilenceOver } from '../shared/level-perks';
import { listAll } from '../shared/list-all';
import { holdRelease } from '../shared/dispute-holds';
import { eachSafely } from '../shared/each-safely';
import { kindOf, proofOf, cleerWitnessedMove } from '../shared/delivery-rules';
import { courierByName, type CourierUpdate } from '../shared/providers/courier-provider';
import { applyCourierStatus, COURIER_RECORD_MIN_WINDOW_MS } from '../shared/courier-status';

/** How long Cleer keeps retrying a courier that cannot be reached at release time before asking staff to check. */
const COURIER_UNREACHABLE_MS = 72 * 3_600_000;
type Track = (provider: string, ref: string) => Promise<CourierUpdate | null>;
const liveTrack: Track = (provider, ref) => courierByName(provider).track(ref);

/** The courier's own record still says delivered: the latest courier event is "delivered", with no failure after it. */
const courierRecordSaysDelivered = (shipment: any, events: any[]) => {
  if (shipment?.status !== 'DELIVERED') return false;
  const fromCourier = events.filter((e: any) => e.source === 'COURIER_API' && ['DELIVERED', 'FAILED', 'CANCELLED'].includes(e.type))
    .sort((x: any, y: any) => String(x.occurredAt).localeCompare(String(y.occurredAt)));
  return fromCourier.at(-1)?.type === 'DELIVERED';
};

/**
 * v5 — call from evaluate-deadlines handler (add `await runAutoRelease(client)` before the final log line)
 * and schedule evaluate-deadlines hourly instead of daily (see backend.ts).
 *
 * Rules:
 *  - READY_FOR_RELEASE + releaseEligibleAt passed + not blocked + proof of delivery for this kind of delivery
 *    (shared/delivery-rules.ts): the buyer confirmed, or the code was typed at the handover (where a code is used), or
 *    the courier Cleer booked still says delivered when asked again now, or staff approved release for this delivery
 *      → PROCESSING_RELEASE (process-payouts picks it up).
 *  - Otherwise (bus waybill, the seller's own courier, no code typed) and buyer silent
 *      → block + SILENT_BUYER exception for admin review of the proof chain.
 *  - autoReleaseBlocked (issue reported / late claim / courier failed) → never auto-release.
 */
/** Milestones: buyer silent for 72h after the seller marked one ready → it releases, unless the deal is in dispute or on hold. */
export async function runMilestoneSilence(client: any) {
  const nowMs = Date.now(), now = new Date(nowMs).toISOString();
  const ready = await listAll<any>((nextToken) => client.models.Milestone.milestonesByStatus({ status: 'READY_FOR_RELEASE' }, { nextToken }));
  await eachSafely(ready, 'silent milestones', async (m) => {
    if (!milestoneSilenceOver(m, nowMs)) return;
    const { data: a } = await client.models.Agreement.get({ id: m.agreementId });
    if (!a || a.status !== 'IN_PROGRESS' || a.activeMilestoneId !== m.id || a.autoReleaseBlocked || a.payoutHold) return;
    // Legacy deals without a funding timestamp need buyer confirmation or staff review.
    const fundedAt = Date.parse(a.fundedAt ?? '');
    if (!Number.isFinite(fundedAt) || nowMs - fundedAt < RULES.inspection.milestoneSilenceMs) return;
    const releaseEligibleAt = new Date(nowMs + RULES.release.coolOffMs).toISOString();
    // Conditional: a dispute or release that landed meanwhile must not be overwritten.
    const moved = await client.graphql({ query: `mutation SilentMilestone($input: UpdateMilestoneInput!, $condition: ModelMilestoneConditionInput) { updateMilestone(input: $input, condition: $condition) { id } }`,
      variables: { input: { id: m.id, status: 'PROCESSING_RELEASE', releaseEligibleAt, lastUpdatedBy: 'AUTO_RELEASE' }, condition: { status: { eq: 'READY_FOR_RELEASE' } } } }).catch(() => null);
    if (!moved || moved.errors?.length || !moved.data?.updateMilestone) return;
    if (a.senderId) await createActivityRecord(client, a.senderId, 'PAYMENT', 'Milestone released', `“${m.name}” was released: no response in 72 hours.`, a.id);
    if (a.recipientId) await createActivityRecord(client, a.recipientId, 'PAYMENT', 'Milestone released', `The buyer didn’t respond in 72 hours, so “${m.name}” is on its way to you.`, a.id);
  });
}

export async function runAutoRelease(client: any, track: Track = liveTrack) {
  const now = new Date().toISOString();
  const due = await listAll<any>((nextToken) => client.models.Agreement.agreementsByStatus({ status: 'READY_FOR_RELEASE' }, { limit: 500, nextToken }));
  await eachSafely(due, 'auto-releases', async (a) => {
    if (!a.releaseEligibleAt || a.releaseEligibleAt > now || a.autoReleaseBlocked || a.payoutHold) return;
    // A rider's fee is released by its own sweep (advanceRiderFees), which waits for the rider's bank account.
    // Released from here it went to payout with no account, was put on hold, and could never be paid.
    if (a.serviceKind === 'RIDER_DELIVERY') return;
    // A release window that ran across a day couriers were not moving is extended by that day: a buyer waiting on a
    // second attempt or a return must not be released against because nothing could move.
    if (a.activeShipmentId && a.inspectionWindowSec > 0) {
      const eligible = Date.parse(a.releaseEligibleAt), shipment = (await client.models.Shipment.get({ id: a.activeShipmentId })).data;
      if (pausedDeadline(eligible, eligible - a.inspectionWindowSec * 1000, await nonDeliveryDays(client), dealStates(a, shipment)) > Date.now()) return;
    }
    // The payout waits RULES.release.coolOffMs, as after the buyer's own release: the buyer can still report a problem
    // in that time (Edge-Del-Late), and a report stops the payout.
    const release = (waitMs: number = RULES.release.coolOffMs) => updateAgreementIf(client, {
      id: a.id, status: 'PROCESSING_RELEASE', releaseEligibleAt: new Date(Date.now() + waitMs).toISOString(), lastUpdatedBy: 'AUTO_RELEASE',
    }, { and: [
      { status: { eq: 'READY_FOR_RELEASE' } },
      { releaseEligibleAt: { eq: a.releaseEligibleAt } },
      { or: [{ autoReleaseBlocked: { attributeExists: false } }, { autoReleaseBlocked: { ne: true } }] },
      { or: [{ payoutHold: { attributeExists: false } }, { payoutHold: { ne: true } }] },
    ] });
    if (!a.activeShipmentId) {
      // Services / digital: existing behaviour.
      await release();
      return;
    }
    // All pages: frequent rider GPS updates can push the buyer's confirmation past the first page.
    const events = await listAll<any>(nextToken => client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: a.activeShipmentId }, { nextToken }));
    const shipment = (await client.models.Shipment.get({ id: a.activeShipmentId })).data;
    const kind = kindOf(shipment), proof = proofOf(kind);
    const released = async (why: string, sellerWhy = 'The buyer’s check time ended with no problem reported.', waitMs: number = RULES.release.coolOffMs) => {
      const moved = await release(waitMs);
      if (!moved) return;
      const hours = Math.round(waitMs / 3_600_000);
      // Delivered with the handover code: nothing more to wait for, so neither side is told of a further wait.
      if (a.senderId) await createActivityRecord(client, a.senderId, 'PAYMENT', 'Funds released', waitMs > 0 ? `${why} You can still report a problem in the next ${hours} hours.` : why, a.id);
      if (a.recipientId) await createActivityRecord(client, a.recipientId, 'PAYMENT', 'Payment released', waitMs > 0 ? `${sellerWhy} Cleer pays you out in ${hours} hours, once the buyer’s time to report a problem has passed.` : `${sellerWhy} Your payout is on its way.`, a.id);
    };
    // A trusted person's approval counts as the buyer's only when Cleer's own record shows the item moved. Older
    // rows written before that rule are ignored here too.
    const buyerConfirmed = events.some((e: any) => e.type === 'BUYER_CONFIRMED' && (e.source !== 'TRUSTED_PERSON' || cleerWitnessedMove(shipment)));
    const codeTyped = proof === 'CODE' && events.some((e: any) => e.type === 'CODE_CONFIRMED');
    // Staff checked the proof and approved releasing on this delivery (release.unblock).
    const staffApproved = a.releaseApprovedFor === a.activeShipmentId;
    const waitMs = releaseWaitMs(codeTyped);
    if (buyerConfirmed) return released('You confirmed you received it, so the money is going to the seller.', 'The buyer confirmed they received it.', waitMs);
    if (codeTyped || staffApproved) return released(codeTyped ? 'Your check time ended with no problem reported, so the money is going to the seller.' : 'The release window ended with no problem reported.', undefined, waitMs);
    if (proof === 'COURIER_RECORD' && courierRecordSaysDelivered(shipment, events)) {
      // Ask the courier again now: a failed or returned delivery it reported since must stop the release.
      let now_: CourierUpdate | null = null;
      try { now_ = await track(shipment.provider, shipment.providerRef); } catch { now_ = null; }
      if (now_?.status === 'DELIVERED') return released('The courier delivered it and the check time ended with no problem reported.');
      if (now_ && ['FAILED', 'CANCELLED'].includes(now_.status)) {
        await applyCourierStatus(client, shipment, shipment.provider, now_); // records it and places the hold
        return;
      }
      // The courier could not be reached (or gave no answer): try again on the next run, then ask staff.
      if (Date.now() - Date.parse(a.releaseEligibleAt) < COURIER_UNREACHABLE_MS) return;
      await holdRelease(client, a, 'COURIER_UNREACHABLE', 'AUTO_RELEASE');
      await client.models.ExceptionCase.create({ id: `COURIER-UNREACHABLE-${a.id}-${a.activeShipmentId}`, kind: 'SILENT_BUYER', severity: 'MEDIUM', status: 'OPEN', agreementId: a.id, userId: a.senderId,
        summary: 'Buyer silent and the courier could not be reached to confirm the delivery at release time',
        suggestedAction: 'Check the delivery with the courier. Release if it was delivered; if not, contact the buyer and seller.', createdAt: now }).catch(() => undefined);
      return;
    }
    await holdRelease(client, a, 'SILENT_BUYER_WEAK_PROOF', 'AUTO_RELEASE');
    await client.models.ExceptionCase.create({ id: `SILENT-BUYER-${a.id}-${a.activeShipmentId}`, kind: 'SILENT_BUYER', severity: 'MEDIUM', status: 'OPEN', agreementId: a.id, userId: a.senderId,
      summary: 'Release window ended; buyer silent and no delivery code / confirmation on file',
      suggestedAction: 'Review proof chain (photos, GPS, waybill, courier POD). Call buyer. Release if proof is consistent.', createdAt: now }).catch(() => undefined);
    // Neither side is left wondering why nothing happened.
    if (a.senderId) await createActivityRecord(client, a.senderId, 'DELIVERY', 'Did you get your item?', 'Your check time has ended. Confirm in Cleer if you received the item, or report a problem. Cleer is checking the delivery.', a.id).catch(() => undefined);
    if (a.recipientId) await createActivityRecord(client, a.recipientId, 'DELIVERY', 'Payment waiting for a check', 'The buyer has not confirmed yet. Cleer is checking the delivery proof before releasing your payment.', a.id).catch(() => undefined);
  });
}

/**
 * Deals held under the old rule, when a courier's own delivered record did not count: ask the courier again and, if
 * it still says delivered, give the buyer a fresh full check period (never an instant release). Runs until none are left.
 */
export async function reviewCourierHolds(client: any, track: Track = liveTrack) {
  const held = await listAll<any>((nextToken) => client.models.Agreement.agreementsByStatus({ status: 'READY_FOR_RELEASE' }, { limit: 500, nextToken }));
  await eachSafely(held.filter(a => a.autoReleaseBlocked && a.autoReleaseBlockReason === 'SILENT_BUYER_WEAK_PROOF' && a.activeShipmentId && !a.payoutHold), 'courier holds', async (a) => {
    const shipment = (await client.models.Shipment.get({ id: a.activeShipmentId })).data;
    if (kindOf(shipment) !== 'COURIER_BOOKED') return;
    const events = await listAll<any>(nextToken => client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: a.activeShipmentId }, { nextToken }));
    if (!courierRecordSaysDelivered(shipment, events)) return;
    let latest: CourierUpdate | null = null;
    try { latest = await track(shipment.provider, shipment.providerRef); } catch { return; }
    if (latest?.status !== 'DELIVERED') return;
    const windowMs = Math.max(COURIER_RECORD_MIN_WINDOW_MS, (a.inspectionWindowSec ?? 0) * 1000, 24 * 3_600_000);
    const eligible = new Date(Date.now() + windowMs).toISOString();
    const moved = await updateAgreementIf(client, { id: a.id, autoReleaseBlocked: false, autoReleaseBlockReason: null, releaseEligibleAt: eligible, inspectionWindowSec: Math.round(windowMs / 1000), remindersSent: [], lastUpdatedBy: 'AUTO_RELEASE' },
      { and: [{ status: { eq: 'READY_FOR_RELEASE' } }, { autoReleaseBlockReason: { eq: 'SILENT_BUYER_WEAK_PROOF' } }] });
    if (!moved) return;
    const hours = Math.round(windowMs / 3_600_000);
    if (a.senderId) await createActivityRecord(client, a.senderId, 'DELIVERY', 'Did you get your item?', `The courier recorded the delivery. You have ${hours} hours to confirm or report a problem. After that the money is released to the seller.`, a.id).catch(() => undefined);
    if (a.recipientId) await createActivityRecord(client, a.recipientId, 'DELIVERY', 'Payment on its way soon', `The courier's delivery record counts now. The buyer has ${hours} hours to check the item; then your payment is released unless they report a problem.`, a.id).catch(() => undefined);
  });
}

/** A dispute raised after delivery was confirmed / window passed is a late claim → needs seller packing proof. */
export const isLateClaim = (a: any, shipment: any) =>
  !!shipment && (shipment.status === 'CONFIRMED' || (a.releaseEligibleAt && a.releaseEligibleAt < new Date().toISOString()));
