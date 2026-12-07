import { createActivityRecord } from '../shared/activity.utils';
import { RULES, reminderPoints } from '../shared/rules';
import { listAll } from '../shared/list-all';
import { eachSafely } from '../shared/each-safely';

/**
 * v6 · buyer urgency reminders. Runs with mode 'autoRelease' (schedule every 5 minutes so the 15m point is hit).
 * Each point fires once (Agreement.remindersSent). Push + SMS via dispatch-activity-notification;
 * users abroad get WhatsApp/email through their otpChannel (see dispatch function).
 */
export async function runReleaseReminders(client: any) {
  const now = Date.now();
  const data = await listAll<any>(nextToken => client.models.Agreement.agreementsByStatus({ status: 'READY_FOR_RELEASE' }, { limit: 500, nextToken }));
  await eachSafely(data, 'release reminders', async (a) => {
    if (!a.releaseEligibleAt || a.autoReleaseBlocked || !a.senderId) return;
    const left = Date.parse(a.releaseEligibleAt) - now;
    if (!(left > 0)) return;
    const windowMs = (a.inspectionWindowSec ?? RULES.inspection.standardMs / 1000) * 1000;
    const sent = new Set<string>(a.remindersSent ?? []);
    // Only the most urgent unsent point that has been reached (avoids a burst if the job was down).
    const due = reminderPoints(windowMs).filter(p => left <= p.leftMs && !sent.has(p.key));
    if (!due.length) return;
    const p = due[due.length - 1];
    due.forEach(d => sent.add(d.key));
    await createActivityRecord(client, a.senderId, 'DELIVERY', `${p.label} left to check your item`,
      'Report a problem now if anything is wrong. When the time runs out, the money is released to the seller and can’t be reversed.', a.id);
    await client.models.Agreement.update({ id: a.id, remindersSent: [...sent], lastUpdatedBy: 'RELEASE_REMINDERS' });
  });
}
