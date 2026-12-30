import { deliveryFollowups } from '../shared/delivery-followup';
import { watchRiderReturns } from '../shared/rider-return';
import { reviewStuckBookings } from '../shared/delivery-booking';
import { watchDeliveries } from '../shared/delivery-watch';
import { runRetainerReminders } from '../shared/retainer-reminders';
import { syncShipbubbleTracking, syncTrackedShipments } from '../shared/courier-status';
import { bookPaidReturns } from '../shared/return-shipping';
import { courierByName, practiceCourierOff, practiceTrack } from '../shared/providers/courier-provider';
import { FezCourier } from '../shared/providers/fez';
import { ShipbubbleCourier, shipbubbleKey } from '../shared/providers/shipbubble';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/evaluate-deadlines';
import type { Schema } from '../../data/resource';
import { Logger } from "@aws-lambda-powertools/logger";
import { createActivityRecord } from '../shared/activity.utils';
import { formatCurrency } from '../shared/currency.utils';
import { runAutoRelease, reviewCourierHolds, runMilestoneSilence } from './auto-release';
import { decisionOverdue } from '../shared/level-perks';
import { listAll } from '../shared/list-all';
import { eachSafely } from '../shared/each-safely';
import { sweepCancellations } from '../shared/cancel';
import { runRestockAlerts } from '../shared/restock-watch';
import { runRequestNudges } from '../shared/product-requests';
import { runBookingReminders } from './booking-reminders';
import { sweepDepositNoShows } from '../shared/deposit-no-show';
import { sweepJobReminders } from '../shared/job-reminders';
import { runReleaseReminders, remindStagesDueTomorrow } from './reminders';
import { runDailySummaries, summaryDue } from '../shared/wa-bot/daily-summary';
import { WaStore } from '../shared/wa-bot/store';
import { sendTermiiWhatsAppTemplate } from '../shared/termii-whatsapp';

const logger = new Logger({ serviceName: "evaluate-deadlines-sweeper" });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const RESPOND_GRACE_HOURS = 0; // dispute respondBy is already 48h

/**
 * v5 full replacement.
 *  - { mode: 'autoRelease' } (hourly): proof-based auto-release + overdue dispute responses.
 *  - daily (9:00 WAT): the deadline sweeper. Nothing is fast-forwarded by date: goods advance from delivery proof
 *    (handover code, courier POD, buyer confirm) and services and stages from the seller marking the work as done.
 */
export const handler = async (event: any) => {
  if (event?.mode === 'retainerReminders') {
    await runRetainerReminders(client);
    return { success: true };
  }
  if (event?.mode === 'courierTracking') {
    const failures: unknown[] = [];
    // shipbubbleKey() refuses a key meant for the other environment; that shows here as a failure, not a silent skip.
    if (process.env.SHIPBUBBLE_API_KEY) await (async () => syncShipbubbleTracking(client, new ShipbubbleCourier(process.env.SHIPBUBBLE_BASE_URL || 'https://api.shipbubble.com', shipbubbleKey())))().catch(e => failures.push(e));
    // Fez sends no webhooks (sandbox, 26 Nov 2026), so its statuses come from polling.
    if (process.env.FEZ_USER_ID && process.env.FEZ_PASSWORD) {
      const fez = new FezCourier(process.env.FEZ_BASE_URL || 'https://apisandbox.fezdelivery.co/v1', process.env.FEZ_USER_ID, process.env.FEZ_PASSWORD);
      await syncTrackedShipments(client, 'fez', fez).catch(e => failures.push(e));
    }
    // Dellyman's webhooks are untested, so polling carries its statuses either way.
    if (process.env.DELLYMAN_SECRET_ID && (process.env.COURIER_PROVIDERS ?? '').split(',').map(x => x.trim()).includes('dellyman'))
      await (async () => syncTrackedShipments(client, 'dellyman', courierByName('dellyman')))().catch(e => failures.push(e));
    // The practice courier (testing only) steps through its stages by itself; it never counts as courier proof.
    if ((process.env.COURIER_PROVIDERS ?? 'mock').split(',').map(x => x.trim()).includes('mock') && !practiceCourierOff())
      await syncTrackedShipments(client, 'mock', { track: async (ref: string) => practiceTrack(ref) }, 100, 'COURIER_PRACTICE').catch(e => failures.push(e));
    // Returns the seller has paid for are booked here, within a quarter of an hour (return-shipping.ts).
    if (process.env.HANDOVER_CODE_KEY) await bookPaidReturns(client, process.env.HANDOVER_CODE_KEY).catch(e => failures.push(e));
    if (failures.length) {
      // The thrown error alone shows only "Courier tracking had failures"; the reasons go in the log.
      logger.error('COURIER_TRACKING_FAILED', { causes: failures.map(String) });
      throw new AggregateError(failures, 'Courier tracking had failures');
    }
    return { success: true };
  }
  if (event?.mode === 'restock') {
    await runRestockAlerts(client);
    // The 8pm Lagos run also sends sellers' daily summaries (shared/wa-bot/daily-summary.ts). Off without a template.
    const template = process.env.WA_TPL_DAILY || process.env.WA_TPL_UPDATE || '';
    if (process.env.AI_BUDGET_TABLE && /^[A-Za-z0-9-]{4,64}$/.test(template) && summaryDue(Date.now())) {
      const store = new WaStore();
      const result = await runDailySummaries({
        client, optedIn: () => store.dailyAll(), isOn: id => store.daily(id), number: async id => store.linkedNumber(id, (await client.models.User.get({ id })).data ?? null), quiet: n => store.quiet(n),
        claim: key => store.claim(key), send: (to, data) => sendTermiiWhatsAppTemplate(to, template, data),
        firstName: async id => String((await client.models.User.get({ id })).data?.firstName ?? ''),
      }).catch(e => { logger.error('DAILY_SUMMARY_FAILED', { reason: String(e).slice(0, 120) }); return null; });
      if (result) logger.info('Daily summaries', result);
    }
    return { success: true };
  }
  if (event?.mode === 'autoRelease') {
    // Each step runs whatever happened to the one before it. Failures are logged under one alarmed message.
    const failed: string[] = [];
    const step = async (name: string, run: () => Promise<unknown>) => {
      try { await run(); } catch (error) {
        failed.push(name);
        logger.error('DEADLINE_STEP_FAILED', { step: name, error, causes: error instanceof AggregateError ? error.errors.map(String) : undefined });
      }
    };
    if(process.env.DELIVERY_FOLLOWUPS_ENABLED==='true') await step('deliveryFollowups', () => deliveryFollowups(client));
    await step('releaseReminders', () => runReleaseReminders(client)); // v6 buyer urgency (12h/4h/1h · 1h/15m)
    await step('courierHolds', () => reviewCourierHolds(client));
    await step('stuckBookings', async () => {
      for (const status of ['FUNDED', 'IN_PROGRESS'] as const) {
        const rows = await listAll<any>(nextToken => client.models.Agreement.agreementsByStatus({ status }, { filter: { deliveryBookingState: { eq: 'PENDING' } }, limit: 500, nextToken }));
        await reviewStuckBookings(client, rows);
      }
    });
    // Rider returns that stall: alert at 2 hours, treat as lost at 6 (shared/rider-return.ts, RULES.deliveryReturns).
    // No SMS from this job (it has no messaging setup): the seller is told in Cleer and staff call the rider.
    await step('riderReturns', () => watchRiderReturns(client));
    await step('autoRelease', () => runAutoRelease(client));
    await step('milestoneSilence', () => runMilestoneSilence(client));
    await step('overdueDecisions', flagOverdueDecisions);
    await step('overdueDisputes', escalateOverdueDisputes);
    await step('bookingReminders', () => runBookingReminders(client));
    await step('depositNoShows', () => sweepDepositNoShows(client)); // Dep-7: message a customer who hasn't collected, close after the hold time
    await step('jobReminders', () => sweepJobReminders(client)); // Svc-7: remind the seller 3 days before the ready date; tell both if late
    await step('productRequests', () => runRequestNudges(client)); // Find a product: slow shops, unaccepted deals
    await step('cancellations', () => sweepCancellations(client)); // v7: accept 72h · pay 48h · cancel reply 24h → dispute · non-delivery notice
    return { success: !failed.length, failed };
  }

  logger.info("Starting Daily Deadline Sweeper (9:00 AM WAT)");
  const today = new Date().toISOString().split('T')[0];
  const sys = "SYSTEM_DEADLINE_SWEEPER";
  const money = (a: any, amt = a.amount) => formatCurrency(amt, a.currency);

  try {
    // 1. IN_PROGRESS agreements past their date. Nothing is moved towards payment by a date: both sides are reminded.
    // Paginated: a single scan page would silently skip every agreement after the first page.
    const inProgress = await listAll<any>(nextToken => client.models.Agreement.agreementsByStatus({ status: 'IN_PROGRESS' }, { nextToken }));
    // Deliveries that stall without anyone noticing: a late bus, a silent buyer at the park, a courier no-show or gone quiet.
    await watchDeliveries(client, inProgress).catch(e => logger.warn('delivery watch failed', { e: String(e) }));
    for (const a of inProgress.filter(x => x.expectedReleaseDate && x.expectedReleaseDate <= today)) {
      if (a.serviceKind || a.bookingStartsAt) continue;
      const isPhysical = a.category === 'physical_goods' || a.category === 'PHYSICAL_GOODS';
      // Physical goods move only on delivery proof (handover code, courier POD, buyer confirmation). A date is not proof
      // that anything was shipped, so the system never starts a release window for them: it reminds both sides.
      if (isPhysical) {
        const awaitingAck = a.physicalDeliveryContext?.status === 'AWAITING_BUYER_ACKNOWLEDGEMENT';
        if (a.recipientId) await createActivityRecord(client, a.recipientId, 'DELIVERY', awaitingAck ? 'Awaiting Buyer' : 'Delivery due', awaitingAck ? 'The deadline has passed, but we are still waiting for the buyer to acknowledge your delivery details.' : 'The agreed delivery date has passed. Update the delivery in the app so the buyer can confirm.', a.id, money(a), a.description || '');
        if (a.senderId) await createActivityRecord(client, a.senderId, 'DELIVERY', awaitingAck ? 'Action Required' : 'Delivery due', awaitingAck ? 'The deadline has passed, but you must acknowledge the delivery details before the vendor can dispatch the item.' : 'The agreed date has passed. Check the delivery, chat with the seller, or cancel for non-delivery once that option appears.', a.id, money(a), a.description || '');
        continue;
      }
      // Services: a date is not proof that the work was done. The buyer's review time (and the automatic release
      // after it) starts only when the seller marks the work as done. Until then each side is told once.
      // A staged deal is reminded stage by stage, below.
      if (a.disbursementType === 'MILESTONES') continue;
      await tellDueNotDone(a, `service-due-${a.id}`, money(a), a.description || '');
    }

    const ready = await listAll<any>(nextToken => client.models.Agreement.agreementsByStatus({ status: 'READY_FOR_RELEASE' }, { nextToken }));
    for (const a of ready.filter(x => x.expectedReleaseDate && x.expectedReleaseDate <= today)) {
      if (!a.senderId || a.serviceKind) continue;
      const isPhysical = a.category === 'physical_goods' || a.category === 'PHYSICAL_GOODS';
      await createActivityRecord(client, a.senderId, 'AGREEMENT', "Payment Reminder",
        a.autoReleaseBlocked ? 'Cleer is reviewing this agreement. Reply in the chat or dispute if we asked you for anything.'
          : isPhysical ? "Have you received your item? Release the funds or report a problem. If you don't respond, funds release automatically when the window ends."
          : "The due date for this agreement has passed. Have you received your service? Please release the funds or open a dispute.",
        a.id, money(a), a.description || '');
    }

    const activeMs = await listAll<any>(nextToken => client.models.Milestone.milestonesByStatus({ status: 'IN_PROGRESS' }, { nextToken }));
    // Back-4: the day before a stage's date, its seller is reminded to mark it done (once per stage and date).
    await remindStagesDueTomorrow(client, activeMs, Date.now()).catch(e => logger.warn('stage reminders failed', { e: String(e) }));
    for (const m of activeMs.filter(x => x.expectedReleaseDate && x.expectedReleaseDate <= today)) {
      // A stage is never moved towards payment by its date: the seller marks it done, and only then does the buyer's
      // 72 hours of silence count. Each side is told once that the date has passed.
      const { data: a } = await client.models.Agreement.get({ id: m.agreementId });
      if (!a || !['FUNDED', 'IN_PROGRESS'].includes(a.status as string)) continue;
      await tellDueNotDone(a, `stage-due-${m.id}`, money(a, m.amount), m.name || '');
    }

    const readyMs = await listAll<any>(nextToken => client.models.Milestone.milestonesByStatus({ status: 'READY_FOR_RELEASE' }, { nextToken }));
    for (const m of readyMs.filter(x => x.expectedReleaseDate && x.expectedReleaseDate <= today)) {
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

/**
 * The agreed date passed and the seller has not marked the work as done. One reminder to the seller and one note to
 * the buyer (fixed ids, so the daily run never repeats them). Nothing moves towards payment.
 */
async function tellDueNotDone(a: any, key: string, amount: string, description: string) {
  const id = (who: string) => `${key}-${who}`.replace(/[^A-Za-z0-9_-]/g, '').slice(0, 120);
  let sellerName = 'The seller';
  if (a.recipientId) {
    try { sellerName = String((await client.models.User.get({ id: a.recipientId })).data?.firstName ?? '').trim() || sellerName; } catch { /* the plain name is used */ }
  }
  // A notice that is already there (or cannot be written) never stops the sweep.
  if (a.recipientId) await createActivityRecord(client, a.recipientId, 'AGREEMENT', 'Is the work done?',
    'The agreed date has passed. Mark the work as done when it is finished so the buyer can release the money.', a.id, amount, description, id('seller')).catch(() => undefined);
  if (a.senderId) await createActivityRecord(client, a.senderId, 'AGREEMENT', 'Work not marked as done',
    `${sellerName} has not marked the work as done yet. You can message them or report a problem.`, a.id, amount, description, id('buyer')).catch(() => undefined);
}

/** Respondent missed the 48h window → move to IN_REVIEW and tell both sides Cleer will decide on current evidence. */
/** Cleer promises a decision within 72h of a report. Overdue ones go to the top of the queue and alert staff, once each. */
async function flagOverdueDecisions() {
  const now = Date.now();
  const open = await listAll<any>((nextToken) => client.models.Dispute.list({ filter: { or: [{ status: { eq: 'OPEN' } }, { status: { eq: 'UNDER_REVIEW' } }] }, nextToken }));
  await eachSafely(open, 'overdue dispute decisions', async (d) => {
    if (!decisionOverdue(d, now) || d.decisionOverdueAt) return;
    await client.models.Dispute.update({ id: d.id, priority: 'HIGH', decisionOverdueAt: new Date(now).toISOString(), lastUpdatedBy: 'SYSTEM_DEADLINE_SWEEPER' } as any);
    logger.error('DISPUTE_DECISION_OVERDUE', { disputeId: d.id, agreementId: d.agreementId });
    await client.models.ExceptionCase.create({ kind: 'OTHER', severity: 'HIGH', status: 'OPEN', agreementId: d.agreementId, summary: 'Dispute decision is past the 72-hour promise', suggestedAction: 'Decide this dispute now', createdAt: new Date(now).toISOString() });
  });
}

async function escalateOverdueDisputes() {
  const cutoff = new Date(Date.now() - RESPOND_GRACE_HOURS * 3_600_000).toISOString();
  const data = await listAll<any>(nextToken => client.models.Dispute.list({ filter: { stage: { eq: 'AWAITING_RESPONSE' }, respondBy: { le: cutoff } }, limit: 500, nextToken }));
  await eachSafely(data, 'overdue dispute responses', async (d) => {
    // Conditional: a response or a decision that landed since the read must not be overwritten.
    const moved: any = await (client as any).graphql({ query: `mutation EscalateDispute($input: UpdateDisputeInput!, $condition: ModelDisputeConditionInput) { updateDispute(input: $input, condition: $condition) { id } }`,
      variables: { input: { id: d.id, stage: 'IN_REVIEW', status: 'UNDER_REVIEW', priority: 'HIGH', lastUpdatedBy: 'SYSTEM_DEADLINE_SWEEPER' }, condition: { stage: { eq: 'AWAITING_RESPONSE' } } } }).catch(() => null);
    if (!moved || moved.errors?.length || !moved.data?.updateDispute) return;
    await client.models.DisputeMessage.create({ disputeId: d.id, senderId: 'SYSTEM', senderRole: 'SYSTEM', body: 'The response window has ended. A Cleer specialist will now decide using the evidence provided.', participants: d.participants, createdAt: new Date().toISOString() });
    for (const uid of d.participants ?? []) await createActivityRecord(client, uid, 'DISPUTE', 'Dispute moved to review', 'Cleer will decide using the evidence provided so far.', d.agreementId);
  });
}
