import { notificationPreferences, type NotificationChannel } from './notification-preferences';

export interface NotificationDeps {
  /** A channel left out is unavailable. */
  available: Partial<Record<NotificationChannel, boolean>>;
  claim: (id: string, channel: NotificationChannel) => Promise<boolean>;
  sent: (id: string) => Promise<void>;
  send: (channel: NotificationChannel) => Promise<void>;
  /** The WhatsApp number the customer connected (shared/wa-bot/store.ts), or null. */
  whatsappNumber?: () => Promise<string | null>;
}

/** Claim before calling a provider. An unknown send outcome stays pending and is never blindly resent. */
export async function dispatchNotifications(activity: any, user: any, deps: NotificationDeps): Promise<void> {
  const prefs = notificationPreferences(user.notificationPreferences);
  for (const channel of ['push', 'email', 'sms', 'whatsapp'] as const) {
    if (!prefs[channel] || !deps.available[channel]) continue;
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
