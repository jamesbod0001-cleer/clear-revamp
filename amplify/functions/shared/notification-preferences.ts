import { pushText } from './notification-copy';
export type NotificationChannel = 'push' | 'email' | 'sms' | 'whatsapp';
// WhatsApp only ever goes to a number the customer connected to Cleer themselves, so it is on once they do.
export const NOTIFICATION_DEFAULTS = { push: true, email: false, sms: false, whatsapp: true };
export function notificationPreferences(raw: unknown): Record<NotificationChannel, boolean> {
  let parsed: any = raw;
  if (typeof raw === 'string') { try { parsed = JSON.parse(raw); } catch { parsed = {}; } }
  return Object.fromEntries(Object.entries(NOTIFICATION_DEFAULTS).map(([key, fallback]) => [key, typeof parsed?.[key] === 'boolean' ? parsed[key] : fallback])) as Record<NotificationChannel, boolean>;
}
/** Back-3-Reminders switches, kept in the same notificationPreferences JSON as the channels. */
export type ReminderPreference = 'suggestions' | 'quietHours';
export const REMINDER_DEFAULTS: Record<ReminderPreference, boolean> = { suggestions: true, quietHours: true };
export function reminderPreferences(raw: unknown): Record<ReminderPreference, boolean> {
  let parsed: any = raw;
  if (typeof raw === 'string') { try { parsed = JSON.parse(raw); } catch { parsed = {}; } }
  return Object.fromEntries(Object.entries(REMINDER_DEFAULTS).map(([key, fallback]) => [key, typeof parsed?.[key] === 'boolean' ? parsed[key] : fallback])) as Record<ReminderPreference, boolean>;
}
export function notificationAvailability() {
  return { push: process.env.PINPOINT_APP_ID !== 'disabled', email: !!process.env.NOTIFICATION_FROM_EMAIL,
    sms: !!process.env.MESSAGING_PROVIDER && process.env.MESSAGING_PROVIDER !== 'mock',
    whatsapp: process.env.WHATSAPP_NOTIFICATIONS_ENABLED === 'true' && /^[A-Za-z0-9-]{4,64}$/.test(process.env.WA_TPL_UPDATE ?? '') };
}

const parsedPreferences = (raw: unknown): any => {
  if (typeof raw !== 'string') return raw ?? {};
  try { return JSON.parse(raw) ?? {}; } catch { return {}; }
};

/**
 * "Hide notification details", for someone whose phone other people pick up. Kept in the same saved settings as the
 * channel switches. Off unless the person turned it on.
 */
export const pushDetailsHidden = (raw: unknown): boolean => parsedPreferences(raw)?.hideDetails === true;

/** The saved settings with one channel or the privacy switch changed, keeping everything else (the reminder switches too) as it was. */
export function withPreference(raw: unknown, change: Partial<Record<NotificationChannel, boolean>> & { hideDetails?: boolean }) {
  return { ...notificationPreferences(raw), ...reminderPreferences(raw), hideDetails: pushDetailsHidden(raw), ...change };
}

/** Every push is titled "Cleer": no amount or deal detail shows in the title on a lock screen (DESIGN-SCREENS-STATUS). */
export const PUSH_TITLE = 'Cleer';

/**
 * What a push carries: the words on the lock screen and the fields the app reads when it is opened. With details
 * hidden it says only that there is an update, and carries no amount or description for a preview to show.
 */
export function pushContent(activity: { heading?: unknown; supportingText?: unknown; formattedAmount?: unknown; description?: unknown }, hidden: boolean) {
  if (hidden) return { title: PUSH_TITLE, body: 'You have an update', formattedAmount: '', description: '' };
  return { title: PUSH_TITLE, body: pushText(activity.heading, activity.supportingText), formattedAmount: String(activity.formattedAmount || ''), description: String(activity.description || '') };
}
