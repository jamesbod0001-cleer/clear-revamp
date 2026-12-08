import type { WhatsAppInteractive } from '../termii-whatsapp';
import { ACTION_TITLES, type DealAction } from './deals';

/**
 * WA-Chat-Seller: the three deal alerts a seller gets in WhatsApp, with the buttons from the design. The button ids
 * are the assistant's own (`wa_act:<action>:<dealId>`), so a tap runs through the same ownership and status checks as
 * choosing the deal from the menu: a button that is out of date answers "That isn’t available any more".
 */
export type SellerAlertKind = 'newDeal' | 'paid' | 'paidOut';

/** The activity headings, as generate-agreement-activity and process-payouts write them, that each alert answers. */
const KINDS: Record<string, SellerAlertKind> = {
  'Agreement Received': 'newDeal',
  'Confirm a buyer’s amount': 'newDeal',
  'Check your payment in Cleer': 'paid',
  'Payout sent': 'paidOut',
};

const ACTIONS: Record<SellerAlertKind, DealAction[]> = {
  newDeal: ['accept', 'decline'],
  paid: ['track', 'problem'],
  paidOut: ['receipt'],
};

const FOOTER = 'Cleer · Payment held safely until delivery';
const one = (s: unknown, max: number) => String(s ?? '').replace(/\s+/g, ' ').trim().slice(0, max);

export function sellerAlertKind(activity: { heading?: unknown; entityId?: unknown }): SellerAlertKind | null {
  const kind = KINDS[String(activity.heading ?? '')];
  return kind && typeof activity.entityId === 'string' && activity.entityId ? kind : null;
}

/** The alert with buttons, or null when the activity isn't one of the three. */
export function sellerAlertCard(activity: { heading?: unknown; supportingText?: unknown; entityId?: unknown; formattedAmount?: unknown; description?: unknown }): WhatsAppInteractive | null {
  const kind = sellerAlertKind(activity);
  if (!kind) return null;
  const dealId = String(activity.entityId);
  const amount = one(activity.formattedAmount, 30);
  const item = one(activity.description, 80);
  const forItem = item ? ` for ${item}` : '';
  const body = {
    newDeal: [`*New deal*`, `A buyer wants to pay you${amount ? ` *${amount}*` : ''}${forItem}.`, '',
      'Don’t send anything until the money is held safely.'],
    paid: [`*Paid · held safely*`, `The buyer paid${amount ? ` *${amount}*` : ''}${forItem}. It’s held for you.`,
      'Send the item now. You’re paid when the buyer confirms.'],
    paidOut: [`*You’ve been paid*`, one(activity.supportingText, 300) || `${amount} is on its way to your bank.`],
  }[kind].join('\n');
  const options = ACTIONS[kind].map(a => ({ id: `wa_act:${a}:${dealId}`, title: ACTION_TITLES[a] }));
  if (kind === 'newDeal') options.push({ id: 'wa_menu', title: 'Main menu' });
  return { kind: 'buttons', body, footer: FOOTER, options };
}
