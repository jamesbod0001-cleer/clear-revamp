import { runRetainerReminders } from '../shared/retainer-reminders';
import { syncShipbubbleTracking, syncTrackedShipments } from '../shared/courier-status';
import { FezCourier } from '../shared/providers/fez';
import { ShipbubbleCourier } from '../shared/providers/shipbubble';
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
import { runRestockAlerts } from '../shared/restock-watch';
import { runBookingReminders } from './booking-reminders';
import { runReleaseReminders } from './reminders';
import { moveAgreement } from '../shared/agreement-state';
import { inspectionWindowMs, humanWindow } from '../shared/rules';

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
  if (event?.mode === 'retainerReminders') {
    await runRetainerReminders(client);
    return { success: true };
  }
  if (event?.mode === 'courierTracking') {
    const key = process.env.SHIPBUBBLE_API_KEY;
    const failures: unknown[] = [];
    if (key) await syncShipbubbleTracking(client, new ShipbubbleCourier(process.env.SHIPBUBBLE_BASE_URL || 'https://api.shipbubble.com', key)).catch(e => failures.push(e));
    // Fez sends no webhooks (sandbox, 26 Nov 2026), so its statuses come from polling.
    if (process.env.FEZ_USER_ID && process.env.FEZ_PASSWORD) {
      const fez = new FezCourier(process.env.FEZ_BASE_URL || 'https://apisandbox.fezdelivery.co/v1', process.env.FEZ_USER_ID, process.env.FEZ_PASSWORD);
      await syncTrackedShipments(client, 'fez', fez).catch(e => failures.push(e));
    }
    if (failures.length) throw new AggregateError(failures, 'Courier tracking had failures');
    return { success: true };
  }
  if (event?.mode === 'restock') {
    await runRestockAlerts(client);
    return { success: true };
  }
  if (event?.mode === 'autoRelease') {
    try {
      await runReleaseReminders(client); // v6 buyer urgency (12h/4h/1h · 1h/15m)
      await runAutoRelease(client);
      await runMilestoneSilence(client);
      await flagOverdueDecisions();
      await escalateOverdueDisputes();
      await runBookingReminders(client).catch(error => logger.error('Booking reminder run failed', { error }));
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
    // Paginated: a single scan page would silently skip every agreement after the first page.
    const inProgress = await listAll<any>(nextToken => client.models.Agreement.agreementsByStatus({ status: 'IN_PROGRESS' }, { nextToken }));
    for (const a of inProgress.filter(x => x.expectedReleaseDate && x.expectedReleaseDate <= today)) {
      if (a.serviceKind === 'RIDER_DELIVERY' || a.bookingStartsAt) continue;
      const isPhysical = a.category === 'physical_goods' || a.category === 'PHYSICAL_GOODS';
      // Physical goods move only on delivery proof (handover code, courier POD, buyer confirmation). A date is not proof
      // that anything was shipped, so the system never starts a release window for them: it reminds both sides.
      if (isPhysical) {
        const awaitingAck = a.physicalDeliveryContext?.status === 'AWAITING_BUYER_ACKNOWLEDGEMENT';
        if (a.recipientId) await createActivityRecord(client, a.recipientId, 'DELIVERY', awaitingAck ? 'Awaiting Buyer' : 'Delivery due', awaitingAck ? 'The deadline has passed, but we are still waiting for the buyer to acknowledge your delivery details.' : 'The agreed delivery date has passed. Update the delivery in the app so the buyer can confirm.', a.id, money(a), a.description || '');
        if (a.senderId) await createActivityRecord(client, a.senderId, 'DELIVERY', awaitingAck ? 'Action Required' : 'Delivery due', awaitingAck ? 'The deadline has passed, but you must acknowledge the delivery details before the vendor can dispatch the item.' : 'The agreed date has passed. Check the delivery, chat with the seller, or cancel for non-delivery once that option appears.', a.id, money(a), a.description || '');
        continue;
      }
      // Services: the due date starts the buyer's review window. Conditional, so a dispute raised meanwhile wins.
      const windowMs = inspectionWindowMs({ deliveryMethod: a.deliveryMethod, isPerishable: !!a.isPerishable });
      const moved = await moveAgreement(client, a, 'READY_FOR_RELEASE', { releaseEligibleAt: new Date(Date.now() + windowMs).toISOString(), inspectionWindowSec: Math.round(windowMs / 1000), remindersSent: [] }, sys);
      if (!moved) continue;
      processedAgreementIds.add(a.id);
      if (a.recipientId) await createActivityRecord(client, a.recipientId, 'AGREEMENT', "Agreement Auto-Advanced", "Your due date has passed, so the client's review window has started. If you haven't completed the service, contact your client immediately.", a.id, money(a), a.description || '');
      if (a.senderId) await createActivityRecord(client, a.senderId, 'AGREEMENT', "Deadline Reached", `The due date has arrived. Review the service: you have ${humanWindow(windowMs)} to release the funds or open a dispute before they release automatically.`, a.id, money(a), a.description || '');
    }

    const ready = await listAll<any>(nextToken => client.models.Agreement.agreementsByStatus({ status: 'READY_FOR_RELEASE' }, { nextToken }));
    for (const a of ready.filter(x => x.expectedReleaseDate && x.expectedReleaseDate <= today)) {
      if (processedAgreementIds.has(a.id) || !a.senderId || a.serviceKind === 'RIDER_DELIVERY') continue;
      const isPhysical = a.category === 'physical_goods' || a.category === 'PHYSICAL_GOODS';
      await createActivityRecord(client, a.senderId, 'AGREEMENT', "Payment Reminder",
        a.autoReleaseBlocked ? 'Cleer is reviewing this agreement. Reply in the chat or dispute if we asked you for anything.'
          : isPhysical ? "Have you received your item? Release the funds or report a problem. If you don't respond, funds release automatically when the window ends."
          : "The due date for this agreement has passed. Have you received your service? Please release the funds or open a dispute.",
        a.id, money(a), a.description || '');
    }

    const activeMs = await listAll<any>(nextToken => client.models.Milestone.milestonesByStatus({ status: 'IN_PROGRESS' }, { nextToken }));
    for (const m of activeMs.filter(x => x.expectedReleaseDate && x.expectedReleaseDate <= today)) {
      // Conditional: never overwrite a milestone that was disputed or released meanwhile.
      const moved: any = await (client as any).graphql({ query: `mutation AdvanceMilestone($input: UpdateMilestoneInput!, $condition: ModelMilestoneConditionInput) { updateMilestone(input: $input, condition: $condition) { id } }`,
        variables: { input: { id: m.id, status: 'READY_FOR_RELEASE', lastUpdatedBy: sys }, condition: { status: { eq: 'IN_PROGRESS' } } } }).catch(() => null);
      if (!moved || moved.errors?.length || !moved.data?.updateMilestone) continue;
      processedMilestoneIds.add(m.id);
      const { data: a } = await client.models.Agreement.get({ id: m.agreementId });
      if (a?.recipientId) await createActivityRecord(client, a.recipientId, 'AGREEMENT', "Milestone Auto-Advanced", `The due date for "${m.name}" has passed. It was automatically advanced. Please notify your client if there are delays.`, a.id, money(a, m.amount), m.name);
      if (a?.senderId) await createActivityRecord(client, a.senderId, 'AGREEMENT', "Milestone Deadline Reached", `The due date for "${m.name}" has arrived and was auto-advanced. Please review the work and release the funds, or open a dispute.`, a.id, money(a, m.amount), m.name);
    }

    const readyMs = await listAll<any>(nextToken => client.models.Milestone.milestonesByStatus({ status: 'READY_FOR_RELEASE' }, { nextToken }));
    for (const m of readyMs.filter(x => x.expectedReleaseDate && x.expectedReleaseDate <= today)) {
      if (processedMilestoneIds.has(m.id)) continue;
      const { data: a } = await client.models.Agreement.get({ id: m.agreementId });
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
