import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/evaluate-deadlines';
import type { Schema } from '../../data/resource';
import { Logger } from "@aws-lambda-powertools/logger";
import { createActivityRecord } from '../shared/activity.utils';
import { formatCurrency } from '../shared/currency.utils';
import { runAutoRelease, runMilestoneSilence } from './auto-release';
import { decisionOverdue } from '../shared/level-perks';
import { listAll } from '../shared/list-all';
import { sweepCancellations } from '../shared/cancel';
import { runReleaseReminders } from './reminders';

const logger = new Logger({ serviceName: "evaluate-deadlines-sweeper" });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const RESPOND_GRACE_HOURS = 0; // dispute respondBy is already 48h

/**
 * v5 full replacement.
 *  - { mode: 'autoRelease' } (hourly): proof-based auto-release + overdue dispute responses.
 *  - daily (9:00 WAT): the original deadline sweeper, except physical deliveries with a Shipment are NOT
 *    fast-forwarded by date any more — they advance from proof (handover code, courier POD, buyer confirm).
 */
export const handler = async (event: any) => {
  if (event?.mode === 'autoRelease') {
    try {
      await runReleaseReminders(client); // v6 buyer urgency (12h/4h/1h · 1h/15m)
      await runAutoRelease(client);
      await runMilestoneSilence(client);
      await flagOverdueDecisions();
      await escalateOverdueDisputes();
      await sweepCancellations(client); // v7: accept 72h · pay 48h · cancel reply 24h → dispute · non-delivery notice
      return { success: true };
    } catch (error) {
      logger.error('Auto-release run failed', { error });
      return { success: false };
    }
  }

  logger.info("Starting Daily Deadline Sweeper (9:00 AM WAT)");
  const today = new Date().toISOString().split('T')[0];
  const sys = "SYSTEM_DEADLINE_SWEEPER";
  const money = (a: any, amt = a.amount) => formatCurrency(amt, a.currency);

  try {
    const processedAgreementIds = new Set<string>();
    const processedMilestoneIds = new Set<string>();

    // 1. Fast-forward IN_PROGRESS agreements past their date (services + legacy physical flow only)
    const { data: inProgress } = await client.models.Agreement.list({ filter: { status: { eq: "IN_PROGRESS" }, expectedReleaseDate: { le: today } } });
    for (const a of inProgress) {
      const isPhysical = a.category === 'physical_goods' || a.category === 'PHYSICAL_GOODS';

      if (isPhysical && a.activeShipmentId) {
        // v5: tracked delivery — nudge, never advance on date alone.
        if (a.recipientId) await createActivityRecord(client, a.recipientId, 'DELIVERY', 'Delivery due', 'The agreed delivery date has passed. Update the delivery in the app so the buyer can confirm.', a.id, money(a), a.description || '');
        if (a.senderId) await createActivityRecord(client, a.senderId, 'DELIVERY', 'Delivery due', 'The agreed date has passed. Check the delivery timeline, or chat with the seller.', a.id, money(a), a.description || '');
        continue;
      }
      if (isPhysical && a.physicalDeliveryContext?.status === 'AWAITING_BUYER_ACKNOWLEDGEMENT') {
        if (a.senderId) await createActivityRecord(client, a.senderId, 'AGREEMENT', 'Action Required', 'The deadline has passed, but you must acknowledge the delivery details before the vendor can dispatch the item.', a.id, money(a), a.description || '');
        if (a.recipientId) await createActivityRecord(client, a.recipientId, 'AGREEMENT', 'Awaiting Buyer', 'The deadline has passed, but we are still waiting for the buyer to acknowledge your delivery details.', a.id, money(a), a.description || '');
        continue;
      }

      const update: any = { id: a.id, status: "READY_FOR_RELEASE", lastUpdatedBy: sys };
      if (isPhysical && a.physicalDeliveryContext) update.physicalDeliveryContext = { ...a.physicalDeliveryContext, status: "IN_TRANSIT" };
      await client.models.Agreement.update(update);
      processedAgreementIds.add(a.id);

      if (isPhysical) {
        if (a.recipientId) await createActivityRecord(client, a.recipientId, 'AGREEMENT', "Agreement Auto-Advanced", "Your due date has passed! The system advanced this agreement. If you haven't shipped the item yet, contact your buyer immediately.", a.id, money(a), a.description || '');
        if (a.senderId) await createActivityRecord(client, a.senderId, 'AGREEMENT', "Deadline Reached", "The due date has arrived and the system advanced the agreement. Please confirm receipt of your item or open a dispute.", a.id, money(a), a.description || '');
      } else {
        if (a.recipientId) await createActivityRecord(client, a.recipientId, 'AGREEMENT', "Agreement Auto-Advanced", "Your due date has passed! The system advanced this agreement. If you haven't completed the service, contact your client immediately.", a.id, money(a), a.description || '');
        if (a.senderId) await createActivityRecord(client, a.senderId, 'AGREEMENT', "Deadline Reached", "The due date has arrived and the system advanced the agreement. Please review the service and release funds, or open a dispute.", a.id, money(a), a.description || '');
      }
    }

    // 2. Nudge buyers on READY_FOR_RELEASE agreements past their date
    const { data: ready } = await client.models.Agreement.list({ filter: { status: { eq: "READY_FOR_RELEASE" }, expectedReleaseDate: { le: today } } });
    for (const a of ready) {
      if (processedAgreementIds.has(a.id) || !a.senderId) continue;
      const isPhysical = a.category === 'physical_goods' || a.category === 'PHYSICAL_GOODS';
      await createActivityRecord(client, a.senderId, 'AGREEMENT', "Payment Reminder",
        a.autoReleaseBlocked ? 'Cleer is reviewing this agreement. Reply in the chat or dispute if we asked you for anything.'
          : isPhysical ? "Have you received your item? Release the funds or report a problem. If you don't respond, funds release automatically when the window ends."
          : "The due date for this agreement has passed. Have you received your service? Please release the funds or open a dispute.",
        a.id, money(a), a.description || '');
    }

    // 3. Fast-forward overdue milestones
    const { data: activeMs } = await client.models.Milestone.list({ filter: { status: { eq: "IN_PROGRESS" }, expectedReleaseDate: { le: today } } });
    for (const m of activeMs) {
      await client.models.Milestone.update({ id: m.id, status: "READY_FOR_RELEASE", lastUpdatedBy: sys });
      processedMilestoneIds.add(m.id);
      const { data: a } = await m.agreement();
      if (a?.recipientId) await createActivityRecord(client, a.recipientId, 'AGREEMENT', "Milestone Auto-Advanced", `The due date for "${m.name}" has passed. It was automatically advanced. Please notify your client if there are delays.`, a.id, money(a, m.amount), m.name);
      if (a?.senderId) await createActivityRecord(client, a.senderId, 'AGREEMENT', "Milestone Deadline Reached", `The due date for "${m.name}" has arrived and was auto-advanced. Please review the work and release the funds, or open a dispute.`, a.id, money(a, m.amount), m.name);
    }

    // 4. Nudge buyers on overdue READY_FOR_RELEASE milestones
    const { data: readyMs } = await client.models.Milestone.list({ filter: { status: { eq: "READY_FOR_RELEASE" }, expectedReleaseDate: { le: today } } });
    for (const m of readyMs) {
      if (processedMilestoneIds.has(m.id)) continue;
      const { data: a } = await m.agreement();
      if (a?.senderId) await createActivityRecord(client, a.senderId, 'AGREEMENT', "Milestone Payment Reminder", `The due date for milestone "${m.name}" has passed. Please review the work and release the funds, or open a dispute.`, a.id, money(a, m.amount), m.name);
    }

    logger.info("Daily Deadline Sweeper completed successfully.");
    return { success: true };
  } catch (error) {
    logger.error("Deadline Sweeper encountered an error", { error });
    return { success: false, error };
  }
};

/** Respondent missed the 48h window → move to IN_REVIEW and tell both sides Cleer will decide on current evidence. */
/** Cleer promises a decision within 72h of a report. Overdue ones go to the top of the queue and alert staff, once each. */
async function flagOverdueDecisions() {
  const now = Date.now();
  const open = await listAll<any>((nextToken) => client.models.Dispute.list({ filter: { or: [{ status: { eq: 'OPEN' } }, { status: { eq: 'UNDER_REVIEW' } }] }, nextToken }));
  for (const d of open) {
    if (!decisionOverdue(d, now) || d.decisionOverdueAt) continue;
    await client.models.Dispute.update({ id: d.id, priority: 'HIGH', decisionOverdueAt: new Date(now).toISOString(), lastUpdatedBy: 'SYSTEM_DEADLINE_SWEEPER' } as any);
    logger.error('DISPUTE_DECISION_OVERDUE', { disputeId: d.id, agreementId: d.agreementId });
    await client.models.ExceptionCase.create({ kind: 'OTHER', severity: 'HIGH', status: 'OPEN', agreementId: d.agreementId, summary: 'Dispute decision is past the 72-hour promise', suggestedAction: 'Decide this dispute now', createdAt: new Date(now).toISOString() });
  }
}

async function escalateOverdueDisputes() {
  const cutoff = new Date(Date.now() - RESPOND_GRACE_HOURS * 3_600_000).toISOString();
  const { data } = await client.models.Dispute.list({ filter: { stage: { eq: 'AWAITING_RESPONSE' }, respondBy: { le: cutoff } }, limit: 500 });
  for (const d of data) {
    await client.models.Dispute.update({ id: d.id, stage: 'IN_REVIEW', status: 'UNDER_REVIEW', priority: 'HIGH', lastUpdatedBy: 'SYSTEM_DEADLINE_SWEEPER' });
    await client.models.DisputeMessage.create({ disputeId: d.id, senderId: 'SYSTEM', senderRole: 'SYSTEM', body: 'The response window has ended. A Cleer specialist will now decide using the evidence provided.', participants: d.participants, createdAt: new Date().toISOString() });
    for (const uid of d.participants ?? []) await createActivityRecord(client, uid, 'DISPUTE', 'Dispute moved to review', 'Cleer will decide using the evidence provided so far.', d.agreementId);
  }
}
