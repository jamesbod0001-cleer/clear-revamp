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

/**
 * Profile → Notifications, per event (prototype v2). Delivery updates and transaction chat can be turned off; money
 * (funds secured, released, refunded), disputes and account safety always go. Offers & referrals follow the existing
 * "Offers & referral news" switch (User.privacyOffers, off unless turned on), so there is one switch for it, not two.
 * Kept under `events` in the same notificationPreferences JSON as the channels.
 */
export type EventPreference = 'delivery' | 'chat';
export const EVENT_DEFAULTS: Record<EventPreference, boolean> = { delivery: true, chat: true };
export function eventPreferences(raw: unknown): Record<EventPreference, boolean> {
  const events = parsedPreferences(raw)?.events;
  return Object.fromEntries(Object.entries(EVENT_DEFAULTS).map(([key, fallback]) => [key, typeof events?.[key] === 'boolean' ? events[key] : fallback])) as Record<EventPreference, boolean>;
}

const OFFER_WORDS = /\b(referral|referred|welcome bonus|cashback|promo|fee-free|offer ends|special offer)\b/i;
const CHAT_WORDS = /\b(new message|sent you a message|messaged you|replied in (the )?chat|new reply)\b/i;

/**
 * Which switch an activity's notice answers to: 'required' (money, disputes, account safety, anything not otherwise
 * known), 'delivery', 'chat' or 'offers'. A notice about money is never treated as an offer unless it is a referral or
 * promo credit, so funds secured, released and refunded always go.
 */
export function activityEvent(activity: { type?: unknown; heading?: unknown; supportingText?: unknown; id?: unknown } | null | undefined): EventPreference | 'offers' | 'required' {
  const type = String(activity?.type ?? '');
  const heading = String(activity?.heading ?? '');
  if (type === 'DISPUTE') return 'required';
  // Money the person has earned (welcome bonus, cashback, a referral reward) is news about their own balance, not a
  // promotion: it always goes, even with Offers off.
  if (/\bearned\b/i.test(heading)) return 'required';
  if (OFFER_WORDS.test(heading)) return 'offers';
  if (CHAT_WORDS.test(heading)) return 'chat';
  if (type === 'DELIVERY') return 'delivery';
  return 'required';
}

/** Whether this person wants notices about this activity at all (any channel). Must-reach notices always go. */
export function wantsActivity(activity: any, user: { notificationPreferences?: unknown; privacyOffers?: boolean | null } | null | undefined): boolean {
  const kind = activityEvent(activity);
  if (kind === 'required') return true;
  if (kind === 'offers') return user?.privacyOffers === true;
  return eventPreferences(user?.notificationPreferences)[kind];
}

/** The saved settings with one channel or the privacy switch changed, keeping everything else (the reminder and event switches too) as it was. */
export function withPreference(raw: unknown, change: Partial<Record<NotificationChannel, boolean>> & { hideDetails?: boolean; events?: Record<EventPreference, boolean> }) {
  return { ...notificationPreferences(raw), ...reminderPreferences(raw), hideDetails: pushDetailsHidden(raw), events: eventPreferences(raw), ...change };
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
