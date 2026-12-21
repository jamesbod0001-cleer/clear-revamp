import { createActivityRecord } from '../shared/activity.utils';
import { RULES, reminderPoints } from '../shared/rules';
import { listAll } from '../shared/list-all';
import { eachSafely } from '../shared/each-safely';
import { SILENT_BUYER_KEY, silentBuyerDue, tellSellerBuyerSilent, lagosTomorrow, remindStageDue, stageSoonDue } from '../shared/deal-nudges';

/**
 * Back-4 "Ngozi's dress. ₦8,000 is released when she says it fits": stages due tomorrow (Lagos date) remind their
 * seller once. Run by the daily 9:00 sweep with the stages already read.
 */
export async function remindStagesDueTomorrow(client: any, activeStages: any[], now = Date.now()) {
  const tomorrow = lagosTomorrow(now);
  await eachSafely(activeStages.filter(m => m.expectedReleaseDate === tomorrow), 'stage reminders', async (m) => {
    const { data: a } = await client.models.Agreement.get({ id: m.agreementId });
    if (stageSoonDue(m, a, now)) await remindStageDue(client, a, m, now);
  });
}

/**
 * v6 · buyer urgency reminders. Runs with mode 'autoRelease' (schedule every 5 minutes so the 15m point is hit).
 * Each point fires once (Agreement.remindersSent). Push + SMS via dispatch-activity-notification;
 * users abroad get WhatsApp/email through their otpChannel (see dispatch function).
 */
export async function runReleaseReminders(client: any, now = Date.now()) {
  const data = await listAll<any>(nextToken => client.models.Agreement.agreementsByStatus({ status: 'READY_FOR_RELEASE' }, { limit: 500, nextToken }));
  await eachSafely(data, 'release reminders', async (a) => {
    if (!a.releaseEligibleAt || a.autoReleaseBlocked || !a.senderId) return;
    const left = Date.parse(a.releaseEligibleAt) - now;
    if (!(left > 0)) return;
    const windowMs = (a.inspectionWindowSec ?? RULES.inspection.standardMs / 1000) * 1000;
    const sent = new Set<string>(a.remindersSent ?? []);
    const points = reminderPoints(windowMs);
    // Only the most urgent unsent point that has been reached (avoids a burst if the job was down).
    const due = points.filter(p => left <= p.leftMs && !sent.has(p.key));
    // Alerts-Map "The buyer hasn't confirmed yet": the seller hears once, at the buyer's first reminder (or after
    // their quiet hours), that they need not chase the buyer.
    const tellSeller = silentBuyerDue(a, points[0]?.leftMs, now) && await tellSellerBuyerSilent(client, a, now) === 'SENT';
    if (tellSeller) sent.add(SILENT_BUYER_KEY);
    if (!due.length && !tellSeller) return;
    if (due.length) {
      const p = due[due.length - 1];
      due.forEach(d => sent.add(d.key));
      await createActivityRecord(client, a.senderId, 'DELIVERY', `${p.label} left to check your item`,
        'Report a problem now if anything is wrong. When the time runs out, the money is released to the seller and can’t be reversed.', a.id);
    }
    await client.models.Agreement.update({ id: a.id, remindersSent: [...sent], lastUpdatedBy: 'RELEASE_REMINDERS' });
  });
}
