// Alerts-Map and Back-4-Notifications: the alerts that had no backend event. Each is written as an Activity (the
// push, text, email and WhatsApp follow from dispatch-activity-notification, under the person's channel switches),
// with a fixed id so a retry or a re-run of a sweep never tells anyone twice.
//
// Reminders (nothing just happened; something is coming up) wait out the person's quiet hours, like Back-3
// suggestions. Deal events (money arrived, a check finished) always come through.
import { createHash } from 'node:crypto';
import { createActivityRecord } from './activity.utils';
import { reminderPreferences } from './notification-preferences';
import { inQuietHours } from './rules';
import { plainMoney } from './currency.utils';

const lagos = (opts: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat('en-NG', { timeZone: 'Africa/Lagos', ...opts });
/** "3:00 PM, 21 Dec": Nigeria time, as the other deadline reminders write it. */
export const lagosWhen = (ms: number) => `${lagos({ hour: 'numeric', minute: '2-digit' }).format(new Date(ms))}, ${lagos({ day: 'numeric', month: 'short' }).format(new Date(ms))}`;

/** An activity id from its parts, safe for the Activity table and the same on every run. */
export const nudgeId = (kind: string, ...parts: unknown[]) =>
  `${kind}-${createHash('sha256').update(JSON.stringify(parts)).digest('hex').slice(0, 32)}`;

/**
 * Whether a reminder may go to [user] at [nowMs]: not in quiet hours (Lagos time) when they keep quiet hours on, and
 * never to a frozen or closed account. A reminder held back is tried again by the next sweep.
 */
export function reminderMaySendNow(user: { notificationPreferences?: unknown; accountStatus?: string | null } | null | undefined, nowMs: number) {
  if (!user || ['FROZEN', 'CLOSED'].includes(String(user.accountStatus ?? ''))) return false;
  return !(reminderPreferences(user.notificationPreferences).quietHours && inQuietHours(nowMs));
}

/** Saves one alert under a fixed id. True when it is there now (written by this call or an earlier one). */
async function saveOnce(client: any, userId: string, type: 'AGREEMENT' | 'PAYMENT' | 'DELIVERY', heading: string, text: string,
    agreementId: string, id: string, amount?: string, description?: string): Promise<boolean> {
  try {
    await createActivityRecord(client, userId, type, heading, text, agreementId, amount, description ?? undefined, id);
    return true;
  } catch {
    // A write whose answer was lost may still have landed.
    try { return !!(await client.models.Activity.get({ id })).data; } catch { return false; }
  }
}

const isGoods = (a: any) => a?.category === 'physical_goods' || a?.category === 'PHYSICAL_GOODS';
const money = (amount: number, currency?: string | null) => plainMoney(Number(amount) || 0, currency || 'NGN');

// ── Selling · "The buyer hasn't confirmed yet" ──────────────────────────────────────────────────────────────────────

export const SILENT_BUYER_HEADING = 'The buyer hasn’t confirmed yet';
export const SILENT_BUYER_KEY = 'SELLER_SILENT';

/**
 * Edge-Del-Silent as an alert: a delivered item whose buyer has said nothing by their first reminder. The seller is
 * told once per check period that they need not chase the buyer. No promise of payment at the end: a delivery with
 * weak proof is checked by staff first (auto-release.ts), so the text only says what Cleer does meanwhile.
 */
export function silentBuyerDue(a: any, firstReminderLeftMs: number | undefined, nowMs: number) {
  if (!isGoods(a) || !a.recipientId || !a.releaseEligibleAt || a.autoReleaseBlocked || a.payoutHold || a.activeDisputeId) return false;
  if (firstReminderLeftMs === undefined || (a.remindersSent ?? []).includes(SILENT_BUYER_KEY)) return false;
  const left = Date.parse(a.releaseEligibleAt) - nowMs;
  return left > 0 && left <= firstReminderLeftMs;
}

export async function tellSellerBuyerSilent(client: any, a: any, nowMs: number): Promise<'SENT' | 'WAIT'> {
  const { data: seller } = await client.models.User.get({ id: a.recipientId });
  if (!reminderMaySendNow(seller, nowMs)) return 'WAIT';
  const ends = Date.parse(a.releaseEligibleAt);
  const ok = await saveOnce(client, a.recipientId, 'AGREEMENT', SILENT_BUYER_HEADING,
    `Their time to check the item ends at ${lagosWhen(ends)}, Nigeria time. Your ${money(a.amount, a.currency)} is held safely. You don’t need to chase them: Cleer reminds them to check it.`,
    a.id, nudgeId('silent-buyer', a.id, a.releaseEligibleAt), money(a.amount, a.currency), a.description);
  return ok ? 'SENT' : 'WAIT';
}

// ── Selling · a buyer's order is waiting for the seller to accept ────────────────────────────────────────────────

export const ACCEPT_SOON_HEADING = 'A buyer is waiting for you';
export const ACCEPT_SOON_KEY = 'ACCEPT_SOON';
export const ACCEPT_SOON_BEFORE_MS = 12 * 3_600_000;

/**
 * A buyer started a deal and the seller has not accepted it. Twelve hours before it ends on its own
 * (cancel.ts sweepCancellations), the seller is reminded once. A seller who already tapped Accept is waited on for
 * their delivery choice instead (remindToChooseDelivery), so they are left out here.
 */
export function acceptSoonDue(a: any, acceptByMs: number, nowMs: number) {
  if (a.status !== 'AWAITING_RECIPIENT' || a.initiatorRole !== 'SENDER' || !a.recipientId || a.acceptedAt) return false;
  if (a.recipientId === a.senderId || (a.remindersSent ?? []).includes(ACCEPT_SOON_KEY)) return false;
  const left = acceptByMs - nowMs;
  return left > 0 && left <= ACCEPT_SOON_BEFORE_MS;
}

export async function remindSellerToAccept(client: any, a: any, acceptByMs: number, nowMs: number): Promise<'SENT' | 'WAIT'> {
  const { data: seller } = await client.models.User.get({ id: a.recipientId });
  if (!reminderMaySendNow(seller, nowMs)) return 'WAIT';
  const ok = await saveOnce(client, a.recipientId, 'AGREEMENT', ACCEPT_SOON_HEADING,
    `The buyer is waiting for you to accept their ${money(a.amount, a.currency)} order. Accept by ${lagosWhen(acceptByMs)}, Nigeria time, or the deal ends.`,
    a.id, nudgeId('accept-soon', a.id), money(a.amount, a.currency), a.description);
  if (!ok) return 'WAIT';
  const sent: string[] = Array.isArray(a.remindersSent) ? a.remindersSent : [];
  try { await client.models.Agreement.update({ id: a.id, remindersSent: [...sent, ACCEPT_SOON_KEY], lastUpdatedBy: 'SYSTEM_CANCEL_SWEEPER' }); } catch { /* the fixed id keeps it to one */ }
  return 'SENT';
}

// ── Back-4 · a stage is due tomorrow ───────────────────────────────────────────────────────────────────────────────

export const STAGE_SOON_HEADING = 'A stage is due tomorrow';

/** The Lagos calendar date after [nowMs], as YYYY-MM-DD (the form a stage's expectedReleaseDate is saved in). */
export const lagosTomorrow = (nowMs: number) => new Date(nowMs + 3_600_000 + 86_400_000).toISOString().slice(0, 10);

/**
 * "Ngozi's dress. ₦8,000 is released when she says it fits." The day before a stage's agreed date, the seller is
 * reminded to mark it done so the buyer can approve that stage's money. Sent by the daily 9:00 sweep (never in quiet
 * hours); the fixed id keeps it to one per stage and date.
 */
export function stageSoonDue(m: any, a: any, nowMs: number) {
  return m?.status === 'IN_PROGRESS' && m.expectedReleaseDate === lagosTomorrow(nowMs) && !!a?.recipientId &&
    ['FUNDED', 'IN_PROGRESS'].includes(a.status) && !a.activeDisputeId;
}

export async function remindStageDue(client: any, a: any, m: any, nowMs: number): Promise<'SENT' | 'WAIT'> {
  const { data: seller } = await client.models.User.get({ id: a.recipientId });
  if (!reminderMaySendNow(seller, nowMs)) return 'WAIT';
  const amount = money(m.amount, a.currency);
  const ok = await saveOnce(client, a.recipientId, 'AGREEMENT', STAGE_SOON_HEADING,
    `“${m.name || 'This stage'}” is due tomorrow. Mark it done in Cleer when it’s finished, so the buyer can approve the ${amount} for it.`,
    a.id, nudgeId('stage-soon', m.id, m.expectedReleaseDate), amount, m.name || a.description);
  return ok ? 'SENT' : 'WAIT';
}

// ── Payments · a payment held for a name check, and its end ──────────────────────────────────────────────────────

export const NAME_CHECK_SELLER_HEADING = 'Cleer is checking this payment';

/**
 * The seller's side of "Payment came from a different name": the deal is paid, and the money is held while the buyer
 * says who sent it. The seller never sees the payer's name. Said once per charge.
 */
export async function tellSellerNameCheck(client: any, a: any, received: number, currency: string, chargeId: string) {
  if (!a?.recipientId || a.recipientId === a.senderId) return;
  await saveOnce(client, a.recipientId, 'PAYMENT', NAME_CHECK_SELLER_HEADING,
    `${money(received, currency)} is in and held while we check who sent it. You don’t need to do anything. We’ll tell you when the check is done.`,
    a.id, nudgeId('name-check-held', chargeId), money(received, currency), a.description);
}

/** The check is done: the buyer named the sender (the deal goes on), or doesn't know them (the money goes back). */
export async function tellSellerNameCheckDone(client: any, a: any, outcome: 'RESOLVED' | 'REFUNDING', chargeId: string | null | undefined) {
  if (!a?.recipientId || a.recipientId === a.senderId) return;
  const back = outcome === 'REFUNDING';
  await saveOnce(client, a.recipientId, 'PAYMENT', back ? 'Payment going back to the sender' : 'Payment check done',
    back ? 'The buyer doesn’t know who sent this money, so Cleer will return it to the account it came from and end the deal. Don’t send the item.'
      : 'The buyer confirmed who sent the money. The deal carries on as normal.',
    a.id, nudgeId('name-check-done', chargeId ?? a.id), undefined, a.description);
}
