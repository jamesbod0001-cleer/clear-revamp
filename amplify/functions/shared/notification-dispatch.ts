import { notificationPreferences, type NotificationChannel } from './notification-preferences';

export interface NotificationDeps {
  available: Record<NotificationChannel, boolean>;
  claim: (id: string, channel: NotificationChannel) => Promise<boolean>;
  sent: (id: string) => Promise<void>;
  send: (channel: NotificationChannel) => Promise<void>;
}

/** Claim before calling a provider. An unknown send outcome stays pending and is never blindly resent. */
export async function dispatchNotifications(activity: any, user: any, deps: NotificationDeps): Promise<void> {
  const prefs = notificationPreferences(user.notificationPreferences);
  for (const channel of ['push', 'email', 'sms'] as const) {
    if (!prefs[channel] || !deps.available[channel]) continue;
    if (channel === 'push' && !user.deviceToken) continue;
    if (channel === 'email' && (!user.email || user.isEmailVerified !== true)) continue;
    if (channel === 'sms' && !user.phoneNumber) continue;
    const id = `${activity.id}:${channel}`;
    if (!(await deps.claim(id, channel))) continue;
    await deps.send(channel);
    await deps.sent(id);
  }
}
