import { createActivityRecord } from './activity.utils';
import { discoverableByPhone } from './contact-verification';

/** Tells an invited person who already has an account. Sent on publishing, never for a draft that may still fail
 * to go out. Everyone else gets the link the creator shares. Failures don't undo publishing. */
export async function notifyInvitee(client: any, agreement: any, senderId: string) {
  if (!agreement?.invitedPhone) return;
  try {
    const [{ data: found }, { data: me }] = await Promise.all([
      client.models.User.userByPhone({ phoneNumber: agreement.invitedPhone }),
      client.models.User.get({ id: senderId }),
    ]);
    const invitee = found?.find(discoverableByPhone);
    if (!invitee || invitee.id === senderId) return;
    const base = process.env.PUBLIC_WEB_BASE || 'https://cleerpayments.com';
    await createActivityRecord(client, invitee.id, 'AGREEMENT', 'New agreement',
      `${me?.firstName ?? 'Someone'} sent you an agreement for “${agreement.description}”. Open ${base}/a/${agreement.shortCode}`, agreement.id);
  } catch { /* best effort */ }
}
