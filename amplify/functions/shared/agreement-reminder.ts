import { fail } from './auth.utils';
import { createActivityRecord } from './activity.utils';
import { listAll } from './list-all';
import { updateAgreementIf } from './conditional-update';

/** Remind only the participant whose response is outstanding. No money moves. */
export async function sendPendingAgreementReminder(
  client: any, sub: string, agreementId: unknown, firstName: string, automatic = false,
) {
  if (typeof agreementId !== 'string' || !agreementId) fail('NOT_FOUND', 'Agreement not found.');
  const r = await client.models.Agreement.get({ id: agreementId }, {
    selectionSet: ['id', 'status', 'initiatorId', 'senderId', 'recipientId', 'participants', 'description', 'lastReminderAt', 'paymentLinkId', 'storefrontListingId', 'acceptedAt', 'payBy'],
  });
  if (r.errors?.length) fail('REMINDER_UNAVAILABLE', 'We couldn’t load this agreement. Please try again.');
  const a = r.data;
  if (!a || ![a.senderId, a.recipientId, a.initiatorId].includes(sub)) fail('NOT_FOUND', 'Agreement not found.');
  if (!['AWAITING_RECIPIENT', 'AWAITING_FUNDING'].includes(a.status)) fail('NOT_PENDING', 'This agreement no longer needs a reminder.');
  const waitingUser = a.status === 'AWAITING_FUNDING' ? a.recipientId : a.initiatorId;
  const recipient = a.status === 'AWAITING_FUNDING' ? a.senderId
    : a.initiatorId === a.senderId ? a.recipientId : a.senderId;
  if (sub !== waitingUser) fail('REMINDER_NOT_YOUR_TURN', 'The next action is yours. Open the agreement to continue.');
  if (!recipient || recipient === sub || !a.participants?.includes(recipient)) {
    fail('REMINDER_NO_RECIPIENT', 'Share the agreement link with the other person so they can respond.');
  }
  const now = new Date().toISOString();
  if (automatic) {
    if (a.status !== 'AWAITING_FUNDING' || !(a.paymentLinkId || a.storefrontListingId) || a.lastReminderAt ||
        !a.acceptedAt || Date.now() - Date.parse(a.acceptedAt) < 2 * 3_600_000 ||
        !a.payBy || a.payBy <= now) return { ok: false };
    const seller = await client.models.User.get({ id: sub }, { selectionSet: ['paymentLinkReminders', 'accountStatus'] });
    if (seller.errors?.length || seller.data?.paymentLinkReminders !== true ||
        seller.data?.accountStatus === 'FROZEN' || seller.data?.accountStatus === 'CLOSED') return { ok: false };
    const charges = await listAll<any>(nextToken => client.models.Transaction.transactionsByAgreement({ agreementId: a.id }, {
      filter: { or: [{ status: { eq: 'PENDING' } }, { status: { eq: 'SUCCESSFUL' } }] }, nextToken }));
    if (charges.length) return { ok: false };
  }
  if (a.lastReminderAt && Date.now() - Date.parse(a.lastReminderAt) < 12 * 3_600_000) {
    fail('TOO_SOON', 'You can send one reminder every 12 hours.');
  }
  const previous = a.lastReminderAt ?? null;
  const condition = { and: [
    { status: { eq: a.status } },
    { senderId: { eq: a.senderId } }, { recipientId: { eq: a.recipientId } },
    previous ? { lastReminderAt: { eq: previous } } : {
      or: [{ lastReminderAt: { attributeExists: false } }, { lastReminderAt: { attributeType: '_null' } }],
    },
  ] };
  if (!await updateAgreementIf(client, { id: a.id, lastReminderAt: now }, condition)) {
    fail('REMINDER_CHANGED', 'A reminder was already requested or this agreement changed. Refresh before trying again.');
  }
  try {
    const activity = await createActivityRecord(client, recipient, 'AGREEMENT', 'Reminder',
      a.status === 'AWAITING_FUNDING'
        ? automatic
          ? 'You haven’t paid for this order yet. Open Cleer to check the details and pay if you still want it.'
          : `${firstName} is waiting for payment on “${a.description}”. Open the agreement to pay.`
        : `${firstName} is waiting for your response on “${a.description}”.`, a.id);
    if (!activity?.id) throw new Error('Reminder activity was not saved');
  } catch {
    // Release only our reservation. A later reminder must never be reset.
    await updateAgreementIf(client, { id: a.id, lastReminderAt: previous }, { lastReminderAt: { eq: now } });
    fail('REMINDER_UNAVAILABLE', 'We couldn’t send your reminder. Please try again.');
  }
  return { ok: true, message: 'Reminder sent to their Cleer activity.' };
}
