import { createHash } from 'node:crypto';
import { listAll } from '../shared/list-all';
import { updateAgreementIf } from '../shared/conditional-update';

const hour = 3_600_000;
const statuses = ['FUNDED', 'IN_PROGRESS'];
const nigeriaTime = new Intl.DateTimeFormat('en-NG', {
  timeZone: 'Africa/Lagos', weekday: 'short', day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit',
});

function dueStage(a: any, now: number): 'EARLY' | 'SOON' | null {
  const remaining = Date.parse(a.bookingStartsAt) - now;
  if (!(remaining > 0) || remaining > 48 * hour || a.payoutHold || a.autoReleaseBlocked || a.activeDisputeId) return null;
  if (remaining <= 2 * hour) return a.bookingReminderStage === 'SOON' ? null : 'SOON';
  return a.bookingReminderStage ? null : 'EARLY';
}

export async function runBookingReminders(client: any, now = Date.now()) {
  const from = new Date(now).toISOString();
  const until = new Date(now + 48 * hour).toISOString();
  const pages = await Promise.all(statuses.map(status => listAll<any>(nextToken =>
    client.models.Agreement.bookingsByStatusAndStart({ status, bookingStartsAt: { between: [from, until] } }, { nextToken }))));
  const failures: unknown[] = [];
  for (const candidate of pages.flat()) {
    try {
      if (!dueStage(candidate, now)) continue;
      const { data: a, errors } = await client.models.Agreement.get({ id: candidate.id });
      if (errors?.length) throw new Error('Booking lookup failed');
      if (!a?.senderId || !a.recipientId || a.senderId === a.recipientId ||
        !statuses.includes(a.status) || !a.participants?.includes(a.senderId) ||
        !a.participants?.includes(a.recipientId)) continue;
      const stage = dueStage(a, now);
      if (!stage) continue;
      const result = await client.models.User.get({ id: a.recipientId });
      if (result.errors?.length) throw new Error('Booking reminder setting lookup failed');
      const seller = result.data;
      if (seller?.bookingReminders !== true || ['FROZEN', 'CLOSED'].includes(seller.accountStatus)) continue;

      // A deterministic activity ID lets the next sweep recover safely if the projection update is interrupted.
      const id = 'booking-reminder-' + createHash('sha256').update(JSON.stringify([a.id, a.bookingStartsAt, a.senderId, stage])).digest('hex');
      const { data, errors: writeErrors } = await client.models.Activity.create({
        id, userId: a.senderId, type: 'AGREEMENT', entityId: a.id, isRead: false, createdAt: from,
        heading: stage === 'SOON' ? 'Your booking starts soon' : 'Booking reminder',
        supportingText: `Your booking is on ${nigeriaTime.format(new Date(a.bookingStartsAt))} Nigeria time. Open Cleer to check the details or message the seller.`,
      });
      if (writeErrors?.length || !data?.id) {
        const { data: existing, errors: lookupErrors } = await client.models.Activity.get({ id });
        if (lookupErrors?.length || !existing?.id) throw new Error('Booking reminder could not be saved');
      }
      const prior = a.bookingReminderStage ?? null;
      await updateAgreementIf(client, { id: a.id, bookingReminderStage: stage }, { status: { eq: a.status },
        bookingStartsAt: { eq: a.bookingStartsAt },
        ...(prior ? { bookingReminderStage: { eq: prior } } :
          { or: [{ bookingReminderStage: { attributeExists: false } }, { bookingReminderStage: { attributeType: '_null' } }] }) });
    } catch (error) {
      failures.push(error);
    }
  }
  if (failures.length) throw new AggregateError(failures, 'Some booking reminders could not be saved');
}
