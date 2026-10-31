import { createHash } from 'node:crypto';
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

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();
const RESPOND_HOURS = 48;

/** Hash of the stored bytes, taken by the server. A client-supplied hash proves nothing. */
async function contentHash(key: string) {
  const object = await new S3Client({}).send(new GetObjectCommand({ Bucket: process.env.VAULT_BUCKET!, Key: key }));
  return createHash('sha256').update(await object.Body!.transformToByteArray()).digest('hex');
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
export const handler: Schema['disputeAction']['functionHandler'] = async (event) => {
  const { sub } = caller(event);
  const p = typeof event.arguments.payload === 'string' ? JSON.parse(event.arguments.payload) : (event.arguments.payload ?? {});
  const { action } = event.arguments;

  if (action === 'open') {
    const { data: a } = await client.models.Agreement.get({ id: p.agreementId });
    if (!a || !isParticipant(a, sub)) fail('NOT_FOUND');
    if (!['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(a.status!)) fail('NOT_DISPUTABLE', 'This agreement can no longer be disputed.');
    const { data: open } = await client.models.Dispute.disputesByAgreementId({ agreementId: a.id });
    if (open.some(d => d.status === 'OPEN' || d.status === 'UNDER_REVIEW')) fail('ALREADY_OPEN');
    const shipment = a.activeShipmentId ? (await client.models.Shipment.get({ id: a.activeShipmentId })).data : null;
    const late = isLateClaim(a, shipment);
    const respondentId = isBuyer(a, sub) ? a.recipientId : a.senderId;
    // Taken first and conditionally, so a dispute can't lose a race against a release. Remembers where to return on withdrawal.
    const moved = await moveAgreement(client, a, 'DISPUTED', { preDisputeStatus: a.status, autoReleaseBlocked: true, autoReleaseBlockReason: late ? 'LATE_CLAIM' : 'DISPUTE' }, sub);
    if (!moved) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
    const { data: d } = await client.models.Dispute.create({
      agreementId: a.id, milestoneId: p.milestoneId, raisedById: sub, respondentId, reason: p.reason, description: p.description,
      status: 'OPEN', stage: 'AWAITING_RESPONSE', respondBy: new Date(Date.now() + RESPOND_HOURS * 3_600_000).toISOString(),
      isLateClaim: late, priority: late || a.amount >= 500_000 ? 'HIGH' : 'NORMAL', participants: a.participants, lastUpdatedBy: sub,
    });
    if (shipment) await client.models.DisputeEvidence.create({ disputeId: d!.id, agreementId: a.id, submittedById: 'SYSTEM', side: 'SYSTEM', kind: 'DELIVERY_PROOF', note: `Shipment ${shipment.id} · ${shipment.method} · ${shipment.status}${shipment.packingVideoKey ? ' · packing video on file' : ''}`, participants: a.participants, createdAt: new Date().toISOString() });
    if (late) await client.models.ExceptionCase.create({ kind: 'LATE_CLAIM', severity: 'HIGH', status: 'OPEN', agreementId: a.id, userId: sub, summary: 'Dispute raised after delivery confirmation / release window', suggestedAction: shipment?.packingVideoKey ? 'Seller has a packing video — compare with buyer evidence' : 'No packing video. Weigh photos, GPS and waybill; ask seller for more proof', createdAt: new Date().toISOString() });
    if (respondentId) await createActivityRecord(client, respondentId, 'DISPUTE', 'A problem was reported', `Respond within ${RESPOND_HOURS} hours with your side and any proof. Funds stay in escrow.`, a.id);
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
      if (p.key && !String(p.key).startsWith('disputes/')) fail('INVALID_KEY');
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
      if (p.body) await client.models.DisputeMessage.create({ disputeId: d.id, senderId: sub, senderRole: side, body: p.body, participants: d.participants, createdAt: now });
      if (p.accept) {
        // Respondent agrees with the claim. Seller accepting = refund buyer; buyer accepting seller's counter-claim = release.
        const decision = side === 'SELLER' ? 'REFUND_BUYER' : 'RELEASE_TO_SELLER';
        if (!(await moveAgreement(client, a!, decision === 'REFUND_BUYER' ? 'CANCELLED' : 'PROCESSING_RELEASE', { statusReason: `DISPUTE:${decision}`, ...(decision === 'REFUND_BUYER' ? { cancelReason: 'DISPUTE_BUYER', cancelledAt: now } : {}), autoReleaseBlocked: false, releaseEligibleAt: now }, sub))) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
        await client.models.Dispute.update({ id: d.id, status: 'RESOLVED', stage: 'DECIDED', decision, decidedById: sub, decidedAt: now, decisionNote: 'Accepted by respondent', lastUpdatedBy: sub });
      } else {
        await client.models.Dispute.update({ id: d.id, status: 'UNDER_REVIEW', stage: 'IN_REVIEW', lastUpdatedBy: sub });
      }
      return JSON.stringify({ ok: true });
    }
    case 'withdraw': {
      if (sub !== d.raisedById) fail('FORBIDDEN');
      // Back to where it was, with the same release time: withdrawing must never speed up a payout.
      const back = (a as any)?.preDisputeStatus ?? 'IN_PROGRESS';
      if (!(await moveAgreement(client, a!, back, { autoReleaseBlocked: false, autoReleaseBlockReason: null, preDisputeStatus: null }, sub))) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
      await client.models.Dispute.update({ id: d.id, status: 'DISMISSED', stage: 'DECIDED', decisionNote: 'Withdrawn by raiser', decidedAt: now, lastUpdatedBy: sub });
      return JSON.stringify({ ok: true });
    }
    default: fail('UNKNOWN_ACTION');
  }
};
