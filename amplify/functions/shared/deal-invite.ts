import { sendMetaWhatsAppTemplate } from './meta-whatsapp';
import { sendTermiiWhatsAppTemplate, sendTermiiWhatsAppTemplateMedia } from './termii-whatsapp';
import { whatsappProvider } from './whatsapp-provider';

/**
 * Sending a deal made in the WhatsApp chat to the other person (Svc-9: "✅ Sent to Ngozi. I'll tell you here when she
 * pays."). Someone with a Cleer account already hears in the app (agreement-invite.ts). Anyone else gets an approved
 * WhatsApp template (WHATSAPP_DEAL_INVITE_TEMPLATE: the only message WhatsApp allows to someone who hasn't written to
 * Cleer) or, without one, a text message. If neither goes, the seller is told to share the link.
 *
 * The template (Utility), with these variables in this order. Meta refuses a variable at the start or end of the body:
 *   "Hi, {{1}} sent you a deal on Cleer for {{2}}. Cleer holds your payment safely until you have it.
 *
 *    Open the deal: {{3}}
 *
 *    Reply here if you have any questions."
 * Submitted on Termii as cleer_deal_invite on 2026-12-10. Termii's template form only has numbered variables, so the
 * values go as "1" (seller), "2" (item) and "3" (link), the same as WA_TPL_UPDATE.
 *
 * The card version (WHATSAPP_DEAL_INVITE_CARD_TEMPLATE, cleer_deal_invite_card): the same body under a picture header,
 * the "New deal" card with the deal's amount (shared/wa-card.ts, stage `received`). It is used instead of the text one
 * whenever it is set and the card's address can be made; WhatsApp then shows the card at the top, as in the chat.
 */
export type InviteChannel = 'whatsapp' | 'sms' | 'app' | 'none';
export const DEAL_INVITE = { perSenderDay: 30 } as const;

export interface InviteDeps {
  hasAccount(phone: string): Promise<boolean>;
  sendSms(phone: string, text: string): Promise<unknown>;
  limit(name: string, subject: string, max: number, windowSec: number): Promise<boolean>;
  /** The approved template sender for the configured provider, or undefined when no template is set up. */
  template?(phone: string, seller: string, item: string, link: string, card?: string): Promise<unknown>;
}

const one = (s: string, n: number) => s.replace(/\s+/g, ' ').trim().slice(0, n);

/** The text message for someone without WhatsApp from Cleer, under one SMS page where it can be. */
export function inviteSms(seller: string, item: string, link: string) {
  return `Cleer: ${one(seller, 20)} sent you a deal for ${one(item, 40)}. Your payment is held safely until you have it. Open: ${link}`;
}

export async function inviteToDeal(deps: InviteDeps, input: { senderId: string; phone: string; seller: string; item: string; link: string; card?: string }): Promise<InviteChannel> {
  if (!/^\+[1-9]\d{7,14}$/.test(input.phone)) return 'none';
  try { if (await deps.hasAccount(input.phone)) return 'app'; } catch { /* still send */ }
  if (!(await deps.limit('dealInvite', input.senderId, DEAL_INVITE.perSenderDay, 86_400))) return 'none';
  const seller = one(input.seller, 30) || 'Someone', item = one(input.item, 60) || 'a deal';
  if (deps.template) {
    try { await deps.template(input.phone, seller, item, input.link, input.card); return 'whatsapp'; }
    catch (e) { console.warn('deal invite template failed', String((e as Error)?.message ?? e).slice(0, 80)); }
  }
  try { await deps.sendSms(input.phone, inviteSms(seller, item, input.link)); return 'sms'; }
  catch { return 'none'; }
}

/**
 * The template sender for the provider in use, when WHATSAPP_DEAL_INVITE_TEMPLATE names one. With
 * WHATSAPP_DEAL_INVITE_CARD_TEMPLATE too, a message with a card goes through the card template; without a card (no
 * media base), the text one.
 */
export function inviteTemplate(source: Record<string, string | undefined> = process.env, request: typeof fetch = fetch): InviteDeps['template'] {
  const id = (source.WHATSAPP_DEAL_INVITE_TEMPLATE ?? '').trim();
  const cardId = (source.WHATSAPP_DEAL_INVITE_CARD_TEMPLATE ?? '').trim();
  if (!id && !cardId) return undefined;
  if (whatsappProvider(source) === 'termii') {
    const ok = (t: string) => /^[A-Za-z0-9-]{4,64}$/.test(t);
    if (!ok(id) && !ok(cardId)) return undefined;
    return async (phone, seller, item, link, card) => {
      const data = { '1': seller, '2': item, '3': link };
      if (card && ok(cardId)) return sendTermiiWhatsAppTemplateMedia(phone, cardId, data, card, source, request);
      if (!ok(id)) throw new Error('WHATSAPP_NOT_READY');
      return sendTermiiWhatsAppTemplate(phone, id, data, source, request);
    };
  }
  const ok = (t: string) => /^[a-z0-9_]{1,512}$/.test(t);
  if (!ok(id) && !ok(cardId)) return undefined;
  const language = source.WHATSAPP_DEAL_INVITE_LANGUAGE ?? 'en';
  return async (phone, seller, item, link, card) => {
    if (card && ok(cardId)) return sendMetaWhatsAppTemplate(phone, cardId, language, [seller, item, link], source, fetch, card);
    if (!ok(id)) throw new Error('WHATSAPP_NOT_READY');
    return sendMetaWhatsAppTemplate(phone, id, language, [seller, item, link], source);
  };
}

/** What the seller is told after the deal is made. */
export function inviteLine(channel: InviteChannel, who: string, sellerMade: boolean) {
  const after = sellerMade ? 'I’ll tell you here when they pay.' : 'I’ll tell you here when they accept.';
  switch (channel) {
    case 'whatsapp': return `✅ *Sent to ${who} on WhatsApp.* ${after}`;
    case 'sms': return `✅ *Sent to ${who} by text message.* ${after}`;
    case 'app': return `✅ *${who} is on Cleer, so we told them in the app.* ${after}`;
    default: return `*Share the deal link above with ${who}.* We couldn’t send it to them.`;
  }
}
