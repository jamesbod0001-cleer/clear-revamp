import type { WhatsAppInteractive } from '../termii-whatsapp';
import { knownBankName } from '../banks';
import { RULES } from '../rules';
import { ACTION_TITLES, naira, type DealAction } from './deals';
import type { CardSpec, CardStage } from '../wa-card';

/**
 * WA-Chat-Seller and WA-Chat-Pay: the deal alerts a buyer or seller gets in WhatsApp while the chat is open, with the
 * buttons from the design. The button ids are the assistant's own (`wa_act:<action>:<dealId>`), so a tap runs through
 * the same ownership and status checks as choosing the deal from the menu: a button that is out of date answers
 * "That isn’t available any more".
 *
 * Wording follows the code's rule, not the design's "held by Cleer": the money is held through the payment partner,
 * so alerts say "held safely" (docs/DESIGN-REBUILD-PLAN.md).
 */
export type DealAlertKind = 'newDeal' | 'paid' | 'released' | 'payoutSent' | 'buyerPaid' | 'onItsWay' | 'delivered';
/** Kept for older callers. */
export type SellerAlertKind = DealAlertKind;

/** The activity headings, as the backend writes them, that each alert answers, and whose side each is for. */
const KINDS: Record<string, { kind: DealAlertKind; side: 'seller' | 'buyer' }> = {
  'Agreement Received': { kind: 'newDeal', side: 'seller' },
  'Confirm a buyer’s amount': { kind: 'newDeal', side: 'seller' },
  'Check your payment in Cleer': { kind: 'paid', side: 'seller' },
  'Item Received': { kind: 'released', side: 'seller' },
  'Payment Approved': { kind: 'released', side: 'seller' },
  'Release Initiated': { kind: 'released', side: 'seller' },
  'Payout sent': { kind: 'payoutSent', side: 'seller' },
  'Funds Secured': { kind: 'buyerPaid', side: 'buyer' },
  'Rider picked up your item': { kind: 'onItsWay', side: 'buyer' },
  'Courier collected the parcel': { kind: 'onItsWay', side: 'buyer' },
  'Out for delivery': { kind: 'onItsWay', side: 'buyer' },
  'Confirm Item Received': { kind: 'delivered', side: 'buyer' },
};

const ACTIONS: Record<DealAlertKind, DealAction[]> = {
  newDeal: ['accept', 'decline'],
  paid: ['track', 'cantsend', 'problem'],
  released: ['receipt'],
  payoutSent: ['receipt'],
  buyerPaid: ['track', 'askcancel', 'problem'],
  onItsWay: ['track'],
  delivered: ['release', 'problem'],
};

/** Once the seller is paid, the next things they do come first: sell again, or look at their deals (the menu's own ids). */
const AFTER_PAID: DealAlertKind[] = ['released', 'payoutSent'];
const MENU_REPLY_WORDS: Record<string, string> = { wa_sell: 'to sell again', wa_deals: 'to see your deals' };

/** Each alert's card (shared/wa-card.ts): its step on the tracker, in the "Deal created" design. */
export const ALERT_CARDS: Record<DealAlertKind, CardStage> = {
  newDeal: 'received',
  paid: 'funded',
  released: 'earned',
  payoutSent: 'earned',
  buyerPaid: 'paid',
  onItsWay: 'onway',
  delivered: 'release',
};

const FOOTER = RULES.whatsapp.footer;
const one = (s: unknown, max: number) => String(s ?? '').replace(/\s+/g, ' ').trim().slice(0, max);
const first = (s: unknown) => one(s, 60).split(' ')[0] ?? '';

type Activity = { userId?: unknown; heading?: unknown; supportingText?: unknown; entityId?: unknown; formattedAmount?: unknown; description?: unknown };
/**
 * What the alert can say beyond the activity itself, read by the sender: the deal, and the other side's name.
 * Every field is optional; without them the alert still goes out, in plainer words.
 */
export type AlertContext = {
  deal?: { shortCode?: unknown; description?: unknown; amount?: unknown; senderId?: unknown; recipientId?: unknown;
    recipientAccountNumber?: unknown; recipientBankCode?: unknown; inspectionWindowSec?: unknown; category?: unknown; statusReason?: unknown } | null;
  otherName?: string;
};

/** Whether this heading can become an alert with buttons, before anything is read. */
export const isDealAlertHeading = (heading: unknown) => !!KINDS[String(heading ?? '')];

export function dealAlertKind(activity: Activity, ctx: AlertContext = {}): DealAlertKind | null {
  const hit = KINDS[String(activity.heading ?? '')];
  if (!hit || typeof activity.entityId !== 'string' || !activity.entityId) return null;
  // With the deal at hand, only its own buyer or seller gets that side's buttons ("Release Initiated" goes to both).
  const deal = ctx.deal;
  if (deal && activity.userId) {
    const side = deal.senderId === activity.userId ? 'buyer' : deal.recipientId === activity.userId ? 'seller' : null;
    if (side !== hit.side) return null;
  } else if (activity.heading === 'Release Initiated') return null;
  return hit.kind;
}
export const sellerAlertKind = (activity: Activity) => dealAlertKind(activity);

/** The alert with buttons, or null when the activity isn't one of these. */
export function dealAlertCard(activity: Activity, ctx: AlertContext = {}): WhatsAppInteractive | null {
  const kind = dealAlertKind(activity, ctx);
  if (!kind) return null;
  const dealId = String(activity.entityId);
  const deal = ctx.deal ?? undefined;
  const code = /^[A-Z0-9]{4}-[A-Z0-9]{4}(-[A-Z0-9]{4})?$/.test(String(deal?.shortCode ?? '')) ? String(deal!.shortCode) : '';
  const amount = deal && Number(deal.amount) > 0 ? naira(deal.amount) : one(activity.formattedAmount, 30);
  const item = one(deal?.description ?? activity.description, 80);
  const other = one(ctx.otherName, 60);
  const otherFirst = first(other);
  const forItem = item ? ` for ${item}` : '';
  const tag = code ? ` · ${code}` : '';
  const bankName = knownBankName(deal?.recipientBankCode);
  const last4 = /^\d{10}$/.test(String(deal?.recipientAccountNumber ?? '')) ? String(deal!.recipientAccountNumber).slice(-4) : '';
  const bank = bankName && last4 ? `${bankName} •••• ${last4}` : 'your bank account';
  const line = [code, item].filter(Boolean).join(' · ');
  // How long the buyer has to check, in words, when the deal carries it (1 hour after a delivery code, 30 minutes for food).
  const secs = Number(deal?.inspectionWindowSec);
  const windowWords = secs >= 60 ? (secs % 3600 === 0 ? `${secs / 3600} hour${secs === 3600 ? '' : 's'}` : `${Math.round(secs / 60)} minutes`) : '';
  const body = {
    newDeal: [`⏳ *New deal${tag}*`, `${other || 'A buyer'} wants to pay you${amount ? ` *${amount}*` : ''}${forItem}.`,
      'Don’t send anything until the money is held safely.'],
    // Prototype v2 ("Seller · pack and hand over"): PAID in capitals, confirmed by the bank, and never a screenshot.
    paid: ['🛡️ *PAID · held safely*', `${otherFirst || 'The buyer'} paid${amount ? ` *${amount}*` : ''}${code ? ` for ${code}` : forItem}, confirmed by the bank. It’s locked for you.`,
      `Trust this message, never a screenshot. Pack it and send it now; you’re paid when ${otherFirst || 'the buyer'} confirms.`],
    released: [`🎉 *You’ve been paid${tag}*`, `${otherFirst || 'The buyer'} confirmed delivery. Your payment is on its way to ${bank}.`],
    // Prototype v2 ("Seller · get paid and sell again"): what was sent and to which bank, then Sell again and My deals.
    // "Delivered and accepted" only for goods that were released in the ordinary way; any other payout (a service, a
    // stage, a trip back, a decision on a problem) keeps the plain heading, so the message never says more than happened.
    payoutSent: [deal?.category === 'physical_goods' && !one(deal?.statusReason, 5) ? `✅ *Delivered and accepted${tag}*` : `💸 *Payout sent${tag}*`,
      (one(activity.supportingText, 300) || `${amount} sent to your bank account.`).replace('your bank account', bank),
      'Tap *Get receipt* for your receipt.'],
    buyerPaid: ['🛡️ *Paid · held safely*', ...(line ? [line] : []),
      `We’re holding${amount ? ` ${amount}` : ' your payment'}. ${otherFirst || 'The seller'} can see it’s paid and will send the item. Nothing is released until you confirm delivery.`],
    // Prototype v2 ("Buyer · receive, check and release"): the code only when the parcel is in your hands.
    onItsWay: ['🚚 *On its way*', [code, one(activity.supportingText, 200)].filter(Boolean).join(' · '),
      'Give your delivery code only when the parcel is in your hands. Then check it and confirm.'],
    delivered: [`📦 *Delivered${tag}*`, one(activity.supportingText, 300) || 'Your item has been delivered.',
      `Check it now.${windowWords ? ` You have ${windowWords}; after that the seller is paid automatically.` : ''} All good? Confirm to pay the seller. Something wrong? Don’t release. Tap *Report a problem*.`],
  }[kind].filter(Boolean).join('\n');
  const options = [...(AFTER_PAID.includes(kind) ? [{ id: 'wa_sell', title: 'Sell again' }, { id: 'wa_deals', title: 'My deals' }] : []),
    ...ACTIONS[kind].map(a => ({ id: `wa_act:${a}:${dealId}`, title: ACTION_TITLES[a] }))];
  if (kind === 'newDeal') options.push({ id: 'wa_menu', title: 'Main menu' });
  return { kind: 'buttons', ...(kind === 'newDeal' && code ? { header: `Deal ${code}` } : {}), body, footer: FOOTER, options };
}
export const sellerAlertCard = (activity: Activity, ctx: AlertContext = {}) => dealAlertCard(activity, ctx);

const REPLY_WORDS: Record<string, string> = { accept: 'to accept the deal', decline: 'to decline it', track: 'to track delivery', cantsend: 'if you can’t send it', askcancel: 'to cancel your order',
  problem: 'to report a problem', release: 'to confirm and release', receipt: 'for the receipt' };

/**
 * The same alert on its card: the picture with the alert's words as its caption. A WhatsApp message can't carry a
 * picture and buttons together, so the buttons become numbered replies (`options`, for the chat's session, so a typed
 * 1 or 2 does what the button would).
 */
export function dealAlertPicture(activity: Activity, ctx: AlertContext = {}): { card: CardSpec; caption: string; options: string[] } | null {
  const message = dealAlertCard(activity, ctx);
  const kind = dealAlertKind(activity, ctx);
  if (!message || message.kind !== 'buttons' || !kind) return null;
  const choices = message.options.map((o, i) => `*${i + 1}* ${MENU_REPLY_WORDS[o.id] ?? REPLY_WORDS[o.id.split(':')[1] ?? ''] ?? 'for the menu'}`);
  const reply = choices.length === 1 ? `Reply ${choices[0]}.` : `Reply ${choices.slice(0, -1).join(', ')} or ${choices.at(-1)}.`;
  const body = message.body.replace(' Tap *Report a problem*.', '');
  const amount = ctx.deal && Number(ctx.deal.amount) > 0 ? Number(ctx.deal.amount) : undefined;
  return { card: { stage: ALERT_CARDS[kind], amount }, caption: `${body}\n\n${reply}`, options: message.options.map(o => o.id) };
}
