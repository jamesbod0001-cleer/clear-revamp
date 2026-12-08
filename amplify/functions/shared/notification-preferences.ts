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
