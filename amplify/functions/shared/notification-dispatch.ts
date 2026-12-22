import { notificationPreferences, wantsActivity, type NotificationChannel } from './notification-preferences';

export interface NotificationDeps {
  /** A channel left out is unavailable. */
  available: Partial<Record<NotificationChannel, boolean>>;
  claim: (id: string, channel: NotificationChannel) => Promise<boolean>;
  sent: (id: string) => Promise<void>;
  send: (channel: NotificationChannel) => Promise<void>;
  /** The WhatsApp number the customer connected (shared/wa-bot/store.ts), or null. */
  whatsappNumber?: () => Promise<string | null>;
}

/**
 * Notices that go by text and email whatever the person's notification choices (still only to a verified email and a
 * number the account holds): a complaint number, which the Complaint board promises "by text and email, straight away".
 */
const MUST_REACH = ['complaint-'];
export const mustReachEverywhere = (activity: any) => typeof activity?.id === 'string' && MUST_REACH.some(p => activity.id.startsWith(p));

/** Claim before calling a provider. An unknown send outcome stays pending and is never blindly resent. */
export async function dispatchNotifications(activity: any, user: any, deps: NotificationDeps): Promise<void> {
  const prefs = notificationPreferences(user.notificationPreferences);
  const reachAll = mustReachEverywhere(activity);
  // Profile → Notifications per event: delivery updates, chat and offers can be turned off; money never can.
  if (!reachAll && !wantsActivity(activity, user)) return;
  for (const channel of ['push', 'email', 'sms', 'whatsapp'] as const) {
    if (!(prefs[channel] || (reachAll && (channel === 'email' || channel === 'sms'))) || !deps.available[channel]) continue;
    if (channel === 'whatsapp' && !(deps.whatsappNumber && await deps.whatsappNumber())) continue;
    if (channel === 'push' && !user.deviceToken) continue;
    if (channel === 'email' && (!user.email || user.isEmailVerified !== true)) continue;
    // A number the account no longer holds (it has a new owner) gets no texts: they would reach someone else.
    if (channel === 'sms' && (!user.phoneNumber || user.isPhoneVerified === false)) continue;
    const id = `${activity.id}:${channel}`;
    if (!(await deps.claim(id, channel))) continue;
    await deps.send(channel);
    await deps.sent(id);
  }
}
