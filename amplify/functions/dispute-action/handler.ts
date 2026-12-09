import { requireBookingNoShowClaim, bookingNoShowReason } from '../shared/booking-no-show';
import { assertOwnUploads } from '../shared/upload-ownership';
import { randomUUID, createHash } from 'node:crypto';
import { GetObjectCommand, S3Client } from '@aws-sdk/client-s3';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/dispute-action';
import type { Schema } from '../../data/resource';
import { caller, fail, isBuyer, isSeller, isParticipant } from '../shared/auth.utils';
import { createActivityRecord } from '../shared/activity.utils';
import { isLateClaim } from '../evaluate-deadlines/auto-release';
import { moveAgreement } from '../shared/agreement-state';
import { payoutStarted, releasePauseOpen } from '../shared/release-pause';
import { updateAgreementIf } from '../shared/conditional-update';
import { moveAfterDispute, restoredDisputeHold } from '../shared/dispute-holds';
import { returnCaseAction, returnPayer } from '../shared/returns';
import { RULES } from '../shared/rules';
import { agreedCancelReason, needsCancelReview, sendAgreedCancelToReview, closeAgreedCancelReview, CANCEL_NOT_ANSWERED, isShipped } from '../shared/cancel';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();
const RESPOND_HOURS = 48;

/** Hash of the stored bytes, taken by the server. A client-supplied hash proves nothing. */
async function contentHash(key: string) {
  const object = await new S3Client({}).send(new GetObjectCommand({ Bucket: process.env.VAULT_BUCKET!, Key: key }));
  return createHash('sha256').update(await object.Body!.transformToByteArray()).digest('hex');
}

/** Only the case that is holding the agreement's money may move it. */
function requireActiveCase(a: any, d: any) {
  if (a?.status !== 'DISPUTED' || (a.activeDisputeId && a.activeDisputeId !== d.id)) fail('CHANGED', 'This dispute is no longer open on the agreement. Pull to refresh.');
}

/**
 * disputeAction(disputeId, action, payload) — user side of disputes.
 *   open      (disputeId = "new", payload {agreementId, reason, description, milestoneId?})
 *   evidence  {kind, key?, note?, sha256?}
 *   message   {body}
 *   respond   {accept: boolean, body}      respondent accepts (→ refund/release) or contests (→ IN_REVIEW)
 *   withdraw  {}                           raiser withdraws → agreement back to READY_FOR_RELEASE
 * Admin decisions live in admin-action ('dispute.decide').
 */
/** Whether the item had been sent (or delivered/confirmed) before the dispute opened. */
async function itemWasSent(client: any, a: any) {
  if (a?.releaseEligibleAt) return true;
  const before = a?.preDisputeStatus ?? a?.status;
  return isShipped(client, { ...a, status: before });
}

export const handler: Schema['disputeAction']['functionHandler'] = async (event) => {
  const { sub } = caller(event);
  const p = typeof event.arguments.payload === 'string' ? JSON.parse(event.arguments.payload) : (event.arguments.payload ?? {});
  const { action } = event.arguments;

  if (action === 'open') {
    const { data: a } = await client.models.Agreement.get({ id: p.agreementId });
    if (!a || !isParticipant(a, sub)) fail('NOT_FOUND');
    let pending: any = a.pendingDispute;
    if (typeof pending === 'string') pending = JSON.parse(pending);
    if (a.status === 'DISPUTED') {
      if (a.activeDisputeId) {
        const existing = await client.models.Dispute.get({ id: a.activeDisputeId });
        if (existing.errors?.length) fail('LOOKUP_FAILED');
        if (existing.data) {
          if (existing.data.raisedById !== sub) fail('ALREADY_OPEN');
          return JSON.stringify(existing.data);
        }
      }
      if (!pending || pending.raisedById !== sub) fail('ALREADY_OPEN');
    } else {
      // In the pause after a release (the buyer's own or automatic), a problem can still be reported until shortly
      // before the payout is due. Not for deals paid in stages, and never once a payout has started.
      const paused = a.status === 'PROCESSING_RELEASE' && isBuyer(a, sub) && releasePauseOpen(a as any, Date.now()) && !(await payoutStarted(client, a.id));
      if (!['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(a.status!) && !paused) fail('NOT_DISPUTABLE', a.status === 'PROCESSING_RELEASE' ? 'The time to report a problem on this payment has ended. Contact Cleer Support.' : undefined);
      if (typeof p.reason !== 'string' || !p.reason.trim() || typeof p.description !== 'string' || !p.description.trim() || p.description.length > 10000) fail('INVALID_CLAIM');
      if (p.reason === bookingNoShowReason) {
        if (!['FUNDED', 'IN_PROGRESS'].includes(a.status!)) {
          fail('BOOKING_ALREADY_COMPLETED', 'You can only report a missed appointment before marking the service done.');
        }
        requireBookingNoShowClaim(a, sub);
      }
      const previous = await client.models.Dispute.disputesByAgreementId({ agreementId: a.id });
      if (previous.errors?.length) fail('LOOKUP_FAILED');
      if (previous.data.some(d => d.status === 'OPEN' || d.status === 'UNDER_REVIEW')) fail('ALREADY_OPEN');
      const sh = a.activeShipmentId ? (await client.models.Shipment.get({ id: a.activeShipmentId })).data : null;
      pending = { id: randomUUID(), agreementId: a.id, milestoneId: p.milestoneId, raisedById: sub,
        respondentId: isBuyer(a, sub) ? a.recipientId : a.senderId, reason: p.reason, description: p.description,
        priorReleaseBlocked: a.autoReleaseBlocked === true, priorReleaseBlockReason: a.autoReleaseBlockReason ?? null,
        priorAgreementStatus: a.status, isLateClaim: isLateClaim(a, sh), participants: a.participants };
      // Persist the recoverable case intent together with the release hold. A failed case write can be retried safely.
      const condition: any = { status: { eq: a.status }, ...(paused ? { releaseEligibleAt: { eq: a.releaseEligibleAt } } : {}),
        ...(a.autoReleaseBlocked == null
          // Older rows may store an explicit NULL, which still "exists" for DynamoDB; accept missing or not-true.
          ? { or: [{ autoReleaseBlocked: { attributeExists: false } }, { autoReleaseBlocked: { ne: true } }] }
          : { autoReleaseBlocked: { eq: a.autoReleaseBlocked } }) };
      if (a.autoReleaseBlockReason != null) condition.autoReleaseBlockReason = { eq: a.autoReleaseBlockReason };
      const moved = await updateAgreementIf(client, { id: a.id, status: 'DISPUTED', preDisputeStatus: a.status,
        activeDisputeId: pending.id, pendingDispute: JSON.stringify(pending), autoReleaseBlocked: true,
        autoReleaseBlockReason: `DISPUTE:${pending.id}`, lastUpdatedBy: sub }, condition);
      if (!moved) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
    }
    const late = pending.isLateClaim, respondentId = pending.respondentId;
    const shipment = a.activeShipmentId ? (await client.models.Shipment.get({ id: a.activeShipmentId })).data : null;
    const input = { ...pending, status: 'OPEN', stage: 'AWAITING_RESPONSE',
      respondBy: new Date(Date.now() + RESPOND_HOURS * 3_600_000).toISOString(),
      priority: late || a.amount >= 500_000 ? 'HIGH' : 'NORMAL', lastUpdatedBy: sub };
    const created = await client.models.Dispute.create(input as any);
    // Dispute has field-level rules (raisedBy is private), so AppSync returns only the fields that carry their own
    // rule from a create; the rest come back null. Answer with what was saved, filled in by what came back.
    let d: any = created.data
      ? { ...input, ...Object.fromEntries(Object.entries(created.data).filter(([, v]) => v != null)) }
      : null;
    if (created.errors?.length || !d) {
      const existing = await client.models.Dispute.get({ id: pending.id });
      if (existing.errors?.length || !existing.data) fail('CASE_RETRY_REQUIRED', 'Funds are held. Retry opening this case to finish saving it.');
      return JSON.stringify(existing.data);
    }
    if (shipment) await client.models.DisputeEvidence.create({ disputeId: d!.id, agreementId: a.id, submittedById: 'SYSTEM', side: 'SYSTEM', kind: 'DELIVERY_PROOF', note: `Shipment ${shipment.id} · ${shipment.method} · ${shipment.status}${shipment.packingVideoKey ? ' · packing video on file' : ''}`, participants: a.participants, createdAt: new Date().toISOString() });
    if (late) await client.models.ExceptionCase.create({ kind: 'LATE_CLAIM', severity: 'HIGH', status: 'OPEN', agreementId: a.id, userId: sub, summary: 'Dispute raised after delivery confirmation / release window', suggestedAction: shipment?.packingVideoKey ? 'Seller has a packing video — compare with buyer evidence' : 'No packing video. Weigh photos, GPS and waybill; ask seller for more proof', createdAt: new Date().toISOString() });
    if (respondentId) await createActivityRecord(client, respondentId, 'DISPUTE', 'A problem was reported', `Respond within ${RESPOND_HOURS} hours with your side and any proof. Funds stay held safely.`, a.id);
    return JSON.stringify(d);
  }

  const { data: d } = await client.models.Dispute.get({ id: event.arguments.disputeId });
  if (!d || !(d.participants ?? []).includes(sub)) fail('NOT_FOUND');
  if (d.status === 'RESOLVED' || d.status === 'DISMISSED') fail('CLOSED');
  const { data: a } = await client.models.Agreement.get({ id: d.agreementId });
  const side = isBuyer(a, sub) ? 'BUYER' : isSeller(a, sub) ? 'SELLER' : fail('FORBIDDEN');
  const now = new Date().toISOString();

  switch (action) {
    case 'evidence': {
      await assertOwnUploads(client, sub, 'disputes', p.key ? [p.key] : []);
      const { data: ev } = await client.models.DisputeEvidence.list({ filter: { disputeId: { eq: d.id }, submittedById: { eq: sub } } });
      if (ev.length >= 20) fail('TOO_MANY_FILES');
      const { data } = await client.models.DisputeEvidence.create({ disputeId: d.id, agreementId: d.agreementId, submittedById: sub, side, kind: p.kind ?? 'PHOTO', key: p.key, note: p.note, sha256: p.key ? await contentHash(p.key) : null, participants: d.participants, createdAt: now });
      return JSON.stringify(data);
    }
    case 'message': {
      if (!p.body?.trim()) fail('EMPTY');
      const { data } = await client.models.DisputeMessage.create({ disputeId: d.id, senderId: sub, senderRole: side, body: String(p.body).slice(0, 2000), participants: d.participants, createdAt: now });
      return JSON.stringify(data);
    }
    case 'respond': {
      if (sub !== d.respondentId) fail('FORBIDDEN');
      requireActiveCase(a, d);
      if (p.body) await client.models.DisputeMessage.create({ disputeId: d.id, senderId: sub, senderRole: side, body: p.body, participants: d.participants, createdAt: now });
      // An unanswered cancel request: accepting agrees to the cancellation, whichever side asked for it.
      const agreedCancel = d.reason === CANCEL_NOT_ANSWERED;
      const accept = p.accept && d.reason !== bookingNoShowReason;
      const requestMatches = (a as any).cancelRequestedById === d.raisedById;
      if (accept && agreedCancel && (!requestMatches || await needsCancelReview(client, a))) {
        // Larger agreed cancellations are checked by Cleer first, so no money moves here. Staff get a review case that
        // marks the agreement as agreed, so their refund decision uses the agreed terms.
        if (requestMatches) await sendAgreedCancelToReview(client, a, d);
        await client.models.Dispute.update({ id: d.id, status: 'UNDER_REVIEW', stage: 'IN_REVIEW', lastUpdatedBy: sub });
        return JSON.stringify({ ok: true, outcome: 'REVIEW' });
      }
      if (accept) {
        // Respondent agrees with the claim. Seller accepting = refund buyer; buyer accepting seller's counter-claim = release.
        const decision = agreedCancel || side === 'SELLER' ? 'REFUND_BUYER' : 'RELEASE_TO_SELLER';
        // Once the item was sent, a refund needs the item back first: staff decide and arrange the return, so the buyer
        // can't end up with both the item and the money (and the courier cost isn't left on Cleer).
        if (decision === 'REFUND_BUYER' && await itemWasSent(client, a)) {
          const payer = returnPayer(a as any, agreedCancel);
          await client.models.Dispute.update({ id: d.id, status: 'UNDER_REVIEW', stage: 'IN_REVIEW', awaitingReturn: true, returnPayer: payer, lastUpdatedBy: sub } as any);
          await client.models.ExceptionCase.create({ kind: 'RETURN_REVIEW', severity: (a as any).amount >= 500_000 ? 'HIGH' : 'MEDIUM', status: 'OPEN', agreementId: a!.id, userId: d.raisedById,
            summary: `Seller agreed to refund after the item was sent · dispute ${d.id} · return courier paid by the ${payer.toLowerCase()}`,
            suggestedAction: returnCaseAction(payer, RULES.returns.sellerPayMs / 3_600_000), createdAt: now });
          return JSON.stringify({ ok: true, outcome: 'REVIEW' });
        }
        const cancelReason = agreedCancel ? agreedCancelReason(a) : 'DISPUTE_BUYER';
        if (!(await moveAfterDispute(client, a!, decision === 'REFUND_BUYER' ? 'CANCELLED' : 'PROCESSING_RELEASE', { ...restoredDisputeHold(a, d), activeDisputeId: null, pendingDispute: null, statusReason: `DISPUTE:${decision}`, ...(decision === 'REFUND_BUYER' ? { cancelReason, cancelledAt: now } : {}), releaseEligibleAt: now }, sub))) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
        await client.models.Dispute.update({ id: d.id, status: 'RESOLVED', stage: 'DECIDED', decision, decidedById: sub, decidedAt: now, decisionNote: agreedCancel ? 'Cancellation agreed by respondent' : 'Accepted by respondent', lastUpdatedBy: sub });
        return JSON.stringify({ ok: true, outcome: decision });
      } else {
        await client.models.Dispute.update({ id: d.id, status: 'UNDER_REVIEW', stage: 'IN_REVIEW', lastUpdatedBy: sub });
      }
      return JSON.stringify({ ok: true });
    }
    // Edge-Del-Return "Book the return": the buyer asks Cleer to book the courier back to the seller. Staff book it
    // once the side who pays has paid (shared/returns.ts); the money stays held until the item is back.
    case 'bookReturn': {
      if (side !== 'BUYER' || !(d as any).awaitingReturn) fail('NOT_AVAILABLE', 'There is no return to book on this case.');
      if ((d as any).returnBookRequestedAt) return JSON.stringify({ ok: true, requested: true });
      const payer = ((d as any).returnPayer === 'BUYER' ? 'BUYER' : 'SELLER') as 'BUYER' | 'SELLER';
      await client.models.Dispute.update({ id: d.id, returnBookRequestedAt: now, lastUpdatedBy: sub } as any);
      await client.models.ExceptionCase.create({ kind: 'RETURN_REVIEW', severity: 'HIGH', status: 'OPEN', agreementId: a!.id, userId: sub,
        summary: `Buyer asked Cleer to book the return · dispute ${d.id} · paid by the ${payer.toLowerCase()}`,
        suggestedAction: `Book the courier from the buyer to the seller. ${returnCaseAction(payer, RULES.returns.sellerPayMs / 3_600_000)}`, createdAt: now });
      if (payer === 'SELLER' && a!.recipientId) await createActivityRecord(client, a!.recipientId, 'DISPUTE', 'Pay for the return courier',
        `The item is coming back to you. You pay the courier for a wrong or faulty item: Cleer will send you the amount. If it isn’t paid within ${RULES.returns.sellerPayMs / 3_600_000} hours, the buyer keeps the item and is refunded.`, a!.id);
      return JSON.stringify({ ok: true, requested: true });
    }
    // "Adaeze said I can keep it": the buyer tells the seller, who confirms with letKeep. Nothing moves on the buyer's word.
    case 'askKeep': {
      if (side !== 'BUYER' || !(d as any).awaitingReturn) fail('NOT_AVAILABLE');
      if (a!.recipientId) await createActivityRecord(client, a!.recipientId, 'DISPUTE', 'Can the buyer keep the item?',
        'The buyer says you told them to keep it. If you did, open the case and tap “Let them keep it”: they are refunded and nothing is sent back.', a!.id);
      return JSON.stringify({ ok: true });
    }
    // The seller lets the buyer keep the item (no return), or confirms it is back with them: the refund goes out now,
    // less any return courier charge put on the buyer.
    case 'itemBack':
    case 'letKeep': {
      if (side !== 'SELLER' || !(d as any).awaitingReturn) fail('NOT_AVAILABLE', 'There is no return waiting on this case.');
      requireActiveCase(a, d);
      const agreedCancel = d.reason === CANCEL_NOT_ANSWERED;
      const cancelReason = agreedCancel ? agreedCancelReason(a) : 'DISPUTE_BUYER';
      if (!(await moveAfterDispute(client, a!, 'CANCELLED', { ...restoredDisputeHold(a, d), activeDisputeId: null, pendingDispute: null, statusReason: 'DISPUTE:REFUND_BUYER', cancelReason, cancelledAt: now, releaseEligibleAt: now }, sub))) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
      await client.models.Dispute.update({ id: d.id, status: 'RESOLVED', stage: 'DECIDED', decision: 'REFUND_BUYER', awaitingReturn: false, decidedById: sub, decidedAt: now, decisionNote: action === 'letKeep' ? 'Seller let the buyer keep the item' : 'Seller confirmed the item is back', lastUpdatedBy: sub } as any);
      if (a!.senderId) await createActivityRecord(client, a!.senderId, 'DISPUTE', action === 'letKeep' ? 'You can keep the item' : 'The seller has the item back',
        action === 'letKeep' ? 'The seller let you keep it, so nothing goes back. Your refund is on its way.' : 'Your refund is on its way from the money Cleer was holding.', a!.id);
      return JSON.stringify({ ok: true, outcome: 'REFUND_BUYER' });
    }
    case 'withdraw': {
      if (sub !== d.raisedById) fail('FORBIDDEN');
      requireActiveCase(a, d);
      // Back to where it was, with the same release time: withdrawing must never speed up a payout.
      const back = (a as any)?.preDisputeStatus ?? 'IN_PROGRESS';
      if (!(await moveAfterDispute(client, a!, back, { ...restoredDisputeHold(a, d), preDisputeStatus: null, pendingDispute: null, activeDisputeId: null }, sub))) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
      await client.models.Dispute.update({ id: d.id, status: 'DISMISSED', stage: 'DECIDED', decisionNote: 'Withdrawn by raiser', decidedAt: now, lastUpdatedBy: sub });
      await closeAgreedCancelReview(client, d, 'Dispute withdrawn by the person who asked to cancel');
      return JSON.stringify({ ok: true });
    }
    default: fail('UNKNOWN_ACTION');
  }
};
