import { tripBackOf } from './rider-trip-back';
import { RULES } from './rules';
import { createHash } from 'node:crypto';
import { restockStorefrontHandle } from './restock-watch';
import { retainerAlertTarget } from './retainer-reminders';

const H = 3_600_000;
/** How long after the buyer's own release the payout waits (client-write-rules.ts sets the same time). */
export const BUYER_RELEASE_COOL_OFF_MS = RULES.release.coolOffMs;

/**
 * One fixed id per message per stream record, so a retried record cannot write the same activity (and send the
 * same push, SMS, email or WhatsApp message) twice. createActivityRecord treats an existing id as done.
 */
export function agreementActivityId(eventId: string | undefined, userId: string, type: string, heading: string, subject = ''): string | undefined {
  if (!eventId) return undefined;
  return 'agr-' + createHash('sha256').update(JSON.stringify([eventId, userId, type, heading, subject])).digest('hex').slice(0, 40);
}

const about = (ms: number) => {
  if (ms >= H) { const hours = Math.round(ms / H); return `about ${hours} hour${hours === 1 ? '' : 's'}`; }
  const minutes = Math.max(1, Math.round(ms / 60_000));
  return `about ${minutes} minute${minutes === 1 ? '' : 's'}`;
};

/** startInspection writes its own "Item delivered" message with the real window, so the stream must not add a second one. */
export const deliveryNoticeAlreadySent = (newItem: any, oldItem: any) =>
  Number(newItem?.inspectionWindowSec) > 0 && oldItem?.status !== 'DISPUTED' && newItem?.releaseEligibleAt !== oldItem?.releaseEligibleAt;

export const confirmReceiptText = "Confirm receipt once you've received your item. If something is wrong, report a problem instead of confirming.";

type Notice = { heading: string; text: string };

/**
 * What to tell each side when an agreement moves to PROCESSING_RELEASE. The time comes from the stored
 * releaseEligibleAt, never a fixed figure. Null when the code that released has already told both sides.
 */
export function releaseNotices(newItem: any, oldItem: any, nowMs: number): { buyer: Notice; seller: Notice } | null {
  // Meetup handover: startInspection released on the buyer's code and wrote both messages.
  if (newItem?.inspectionWindowSec === 0 && oldItem?.inspectionWindowSec !== 0) return null;
  // A parcel sent back (rider-trip-back.ts): settleTripBack already told both sides who gets what.
  if (tripBackOf(newItem?.statusReason) != null) return null;
  const left = Date.parse(newItem?.releaseEligibleAt ?? '') - nowMs;
  const waits = Number.isFinite(left) && left >= 5 * 60_000;
  const buyerWhen = waits ? `Funds will be released in ${about(left)}.` : 'The payout to the seller is now being processed.';
  const sellerWhen = waits ? `Funds will be released to your payout destination in ${about(left)}.` : 'Your payout is now being processed.';
  if (newItem?.senderId && newItem.lastUpdatedBy === newItem.senderId) {
    return newItem.category === 'physical_goods'
      ? { buyer: { heading: 'Release Initiated', text: `You confirmed receipt of the item. ${buyerWhen}` },
          seller: { heading: 'Item Received', text: `The buyer confirmed receipt! ${sellerWhen}` } }
      : { buyer: { heading: 'Release Initiated', text: `You approved the payment. ${buyerWhen}` },
          seller: { heading: 'Payment Approved', text: `The client approved the payment! ${sellerWhen}` } };
  }
  if (newItem?.lastUpdatedBy === 'AUTO_RELEASE') {
    // A delivered item: auto-release has already told both sides, with the reason.
    if (newItem?.activeShipmentId) return null;
    if (waits) return {
      buyer: { heading: 'Release Initiated', text: `Your check time ended, so the payment is being released to the seller. You can still report a problem for ${about(left)}.` },
      seller: { heading: 'Release Initiated', text: `The buyer’s check time ended. Funds will be released to your payout destination in ${about(left)}, once their time to report a problem has passed.` },
    };
  }
  return { buyer: { heading: 'Release Initiated', text: `The payment for this agreement is being released to the seller. ${buyerWhen}` },
    seller: { heading: 'Release Initiated', text: `The payment for this agreement is being released to you. ${sellerWhen}` } };
}

/** A milestone moved to PROCESSING_RELEASE. Auto-release writes its own messages; only the buyer's approval has the cool-off. */
export function milestoneReleaseNotices(newItem: any, milestoneName: string, nowMs?: number): { buyer: Notice; seller: Notice } | null {
  if (newItem?.lastUpdatedBy === 'AUTO_RELEASE') return null;
  if (newItem?.senderId && newItem.lastUpdatedBy === newItem.senderId) {
    // The stored time when it is later than the usual cool-off (a release soon after a password reset).
    const left = nowMs === undefined ? NaN : Date.parse(newItem?.releaseEligibleAt ?? '') - nowMs;
    const when = `Funds will be released in ${about(Number.isFinite(left) && left > BUYER_RELEASE_COOL_OFF_MS ? left : BUYER_RELEASE_COOL_OFF_MS)}.`;
    return { buyer: { heading: 'Release Initiated', text: `You approved payment for ${milestoneName}. ${when}` },
      seller: { heading: 'Payment Approved', text: `The client approved ${milestoneName}! ${when}` } };
  }
  return { buyer: { heading: 'Release Initiated', text: `Payment for ${milestoneName} is being released to the seller.` },
    seller: { heading: 'Release Initiated', text: `Payment for ${milestoneName} is being released to you.` } };
}

/** Each milestone release already tells the seller the amount that was paid, so the agreement-level message would repeat it with the full total. */
export const paidByMilestones = (agreement: any) => agreement?.disbursementType === 'MILESTONES' || !!agreement?.activeMilestoneId;

/**
 * Whether the agreement-level "Funds Released" goes to the seller when the agreement becomes RELEASED.
 * The last milestone's payout moves the agreement straight from IN_PROGRESS to RELEASED and has its own message.
 * A release decided for the whole agreement (dispute decision, accepted claim) passes through PROCESSING_RELEASE
 * and is paid as one agreement-level payout with no milestone message, so the seller must be told here.
 */
export const sellerNeedsAgreementReleaseNotice = (newItem: any, oldItem: any) =>
  !paidByMilestones(newItem) || oldItem?.status === 'PROCESSING_RELEASE';

/**
 * Where a tapped push opens. Only an activity that points at an agreement opens the agreement; everything else
 * (bank check, identity, shop team, data export) opens the activity itself, which can always be loaded.
 */
export function activityPushRoute(activity: { id?: string; userId?: string; entityId?: unknown; type?: string | null; heading?: string | null }): string {
  const shop = restockStorefrontHandle(activity.entityId);
  if (shop) return `/s/${shop}`;
  const retainer = retainerAlertTarget(activity.entityId);
  if (retainer) return `/p/${retainer.handle}/${retainer.slug}`;
  if (activity.entityId === 'trust:score') return '/profile/trust_score';
  const entity = activity.entityId;
  if (typeof entity === 'string' && /^[A-Za-z0-9_-]{6,80}$/.test(entity) && entity !== activity.userId) {
    // The exact screen to act on: a delivery alert opens the delivery, a dispute alert the dispute.
    if (activity.type === 'DELIVERY') return `/agreements/details/${entity}/delivery`;
    if (activity.type === 'DISPUTE') return `/agreements/details/${entity}/dispute`;
    return `/agreements/details/${entity}`;
  }
  const account = ACCOUNT_ALERT_SCREENS[String(activity.heading ?? '')];
  if (account) return account;
  return activity.id ? `/home/activity/${encodeURIComponent(activity.id)}` : '/home/activity_timeline';
}

/** Account alerts with no deal behind them, by their heading, and the screen where they are fixed. */
export const ACCOUNT_ALERT_SCREENS: Record<string, string> = {
  'That account isn’t in your name': '/profile/payout_destination',
  'That account is already in use': '/profile/payout_destination',
  'Two-step sign-in turned off': '/profile/account_security',
  'NIN check not approved': '/profile/verify_id', // older alerts
  'We couldn’t verify your ID': '/profile/verify_id',
  'ID verification removed': '/profile/verify_id',
  'Business verification not approved': '/profile/verify_business',
  'Business verification removed': '/profile/verify_business',
};
