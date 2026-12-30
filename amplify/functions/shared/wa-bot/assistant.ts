import { deliveryPaymentBlock } from '../payment-eligibility';
import { isGreeting, isMenuWord } from './greeting';
import { createHash, randomBytes } from 'node:crypto';
import type { WhatsAppImage, WhatsAppInteractive, WhatsAppOption } from '../termii-whatsapp';
import { ACTION_TITLES, dealLine, dealSummary, naira, nextActions, RECEIPT_STATUSES, roleOf, STATUS_WORDS, type DealAction } from './deals';
import { ID_TOKEN_TTL_SEC, linkHolds, type LinkAccount, type WaLink, type WaSession, type WaStore } from './store';
import { createStep, prompt as createPrompt, startCreate, type CreateDeps, type Step, type Draft } from './create-flow';
import { dealFromWords, draftFromVoice, heardMessage, maskedPhone, missing, type VoiceAudio, type VoiceDeps } from './voice-deal';
import { inviteLine, sellerInviteLine, type InviteChannel } from '../deal-invite';
import { toolsRequest, toolsTurn, type Features, type ToolsDeps } from './chat-tools';
import { photoConfirm, photoTurn, type ChatPhoto, type PhotoDeps } from './photo-listing';
import { orderRequest, orderTurn, type OrderDeps } from './shop-orders';
import { maskedBuyer, type ChatLine } from './shop-desk';
import { HIDDEN, sellerUnsafe } from './seller-safe';
import { signupStep, signupWelcome, type SignupDeps } from './signup-flow';
import { normalizePayCode, validPayCode } from '../pay-code-guard';
import { currentJob, isRiderTurn, riderChat, type RiderChatDeps } from './rider-chat';
import { collectTotal } from '../level-perks';
import { RULES } from '../rules';
import { bankStart, bankStep, type BankDeps } from './bank-flow';
import { saleStart, saleStep } from './sale-flow';
import { payInChat, payStep, type PayDeps, type PayResult } from './pay-flow';
import { askNewAddress, newAddressTurn, NA_TITLE, type NewAddressDeps } from './new-address-flow';
import { cardFile, type CardSpec } from '../wa-card';
import { commerceRequest, promoButtons, type CommerceRequest, type CommerceReply } from './commerce-assistant';
import { ADD_PRODUCT, OPEN_SHOP, addStart, openShop, shopOpened, shopStart, shopStep, type ShopDeps, type ShopResult } from './shop-flow';
import { sellerOrderRequest, transactionMenuRequest } from './seller-text';
import { inviteSellerMessages } from './seller-promise';
import { FIND_HINT, findRequest, findTurn, WA_FIND, type FindDeps } from './find-flow';
import { plainAnswer, SHOP_REPLIES, shopReplyTurn, shopStopTurn, type PendingAsk, type ShopAskDeps } from '../shop-ask';

const WA = RULES.whatsapp;

type Row = Record<string, any>;
/**
 * `image` is a branded card from WHATSAPP_MEDIA_BASE, sent with the text as its caption: a file there, or a deal stage's
 * card with the deal's amount drawn in (shared/wa-card.ts).
 */
export type Outgoing = { text: string; interactive?: WhatsAppInteractive; /** The card may lead a reply of more than one message (the first-contact welcome, CEO 19 Dec 2026). */ lead?: boolean; image?: string | CardSpec };
export type Incoming = { messageId: string; threadId: string; number: string; name: string; text: string; choiceId?: string; audio?: VoiceAudio; /** A photo and its caption: a seller adding a shop item. */ photo?: ChatPhoto };

export interface AssistantDeps {
  store: Pick<WaStore, 'claim' | 'link' | 'linkNumber' | 'newLinkToken' | 'unlinkNumber' | 'session' | 'saveSession' | 'clearSession'> & Partial<Pick<WaStore, 'newPinToken' | 'setQuiet' | 'linkStatus' | 'touchLink'>>;
  /**
   * The Cleer account a linked number acts for (its User row), read on every message so the link ends as soon as the
   * account's phone changes or it is closed (store.ts linkHolds). Without it, only the idle limit applies.
   */
  account?(userId: string): Promise<LinkAccount>;
  threads: {
    thread(id: string): Promise<Row | undefined>;
    reply(input: { threadId: string; requestId: string; text: string; actor: string; name: string; resolve: boolean; interactive?: WhatsAppInteractive | WhatsAppImage }): Promise<unknown>;
    setAssistantState(threadId: string, status: 'AI' | 'WAITING_HUMAN', userId?: string, force?: boolean): Promise<void>;
  };
  deals(userId: string): Promise<Row[]>;
  deal(id: string): Promise<Row | null>;
  /** Existing Cleer actions, run as the linked customer. They throw "CODE|message" on refusal, as in the app. */
  act(userId: string, action: 'accept' | 'decline' | 'remind' | 'askcancel' | 'agreecancel' | 'refusecancel' | 'cantsend', deal: Row): Promise<string>;
  limit(name: string, subject: string, max: number, windowSec: number): Promise<boolean>;
  /** The public Cleer site (shared/public-web-base.ts). Empty: links can't be built, but greetings and menus still answer. */
  webBase: string;
  /** Starting deals in chat. Without it, "Start a deal" sends a link to the app instead. */
  create?: Pick<CreateDeps, 'payouts' | 'banks' | 'lookup' | 'create'>;
  /** Adding the seller's bank account in chat (bank-flow.ts). Without it, the chat points to the app. */
  bank?: BankDeps;
  /** The customer's first name on Cleer (their WhatsApp profile name can be anything). */
  firstName?(userId: string): Promise<string>;
  /** Creating a Cleer account in chat (WHATSAPP_SIGNUP_ENABLED). Without it, new numbers get the connect link. */
  signup?: Omit<SignupDeps, 'webBase' | 'phone'>;
  /** Money steps use the secure PIN page (/w/pin/:token) instead of signing in to the app (WHATSAPP_PIN_PAGE_ENABLED). */
  pinPage?: boolean;
  /** Where the branded cards are served (https://…/wa). Empty: plain text only. */
  mediaBase?: string;
  /** Signs the deal cards' addresses (WA_CARD_KEY). Empty: the deal cards go without the deal's amount. */
  cardKey?: string;
  /** Riders working a delivery in chat (WHATSAPP_RIDER_CHAT_ENABLED). Without it, riders use their web link or USSD. */
  rider?: RiderChatDeps;
  /**
   * Pauses automatic release on a paid deal when its buyer or seller reports a problem here (shared/dispute-holds.ts),
   * so the payment isn't released while staff look into it. Staff lift the hold as with any other.
   */
  hold?(userId: string, deal: Row): Promise<void>;
  /**
   * PayBtn-5 "Or send the code to Cleer on WhatsApp · We reply with the same page": a pay code typed here is looked up
   * and the seller's checkout page sent back. Only an open code answers; anything else gets the same "not found".
   */
  payCode?(code: string): Promise<{ title: string; seller: string; url: string } | null>;
  /**
   * A deal a seller is offering by link, looked up by its code for a buyer who is not on it yet (prototype v2, "Buyer ·
   * agree and pay, no account"). Null unless it is open to anyone with the link and still waiting for its buyer.
   */
  dealOffer?(code: string): Promise<{ item: string; amount: number; seller: string; verified: boolean; url: string } | null>;
  /** "RATE 5": the app's own rating of a finished deal (growth-action submitRating), as that customer. Throws "CODE|message". */
  rate?(userId: string, dealId: string, stars: number): Promise<void>;
  /** Agree and pay by bank transfer inside the chat, for a buyer with a Cleer account (pay-flow.ts). */
  pay?: Omit<PayDeps, 'limit' | 'webBase' | 'now'>;
  /** Svc-9: starting a deal from a voice note (WHATSAPP_VOICE_DEALS_ENABLED). Needs [create] too. */
  voice?: VoiceDeps;
  /** Optional seller text-to-draft, using the same metered and redacted extraction as voice. */
  sellerText?: (text: string, today: string) => ReturnType<typeof dealFromWords>;
  commerce?: (request: CommerceRequest, userId: string | null) => Promise<CommerceReply>;
  /** Opening a shop and adding products in the chat (shop-flow.ts), as the seller, through the app's shop function. */
  shopFlow?: ShopDeps;
  /** The person's own referral code (created if missing), for "Invite a seller" (seller-promise.ts). */
  inviteCode?: (userId: string) => Promise<string>;
  /** Buying a shop's product in the chat (prototype v2, chat 13): the app's own checkout as the buyer, then pay-flow. */
  shopBuy?: {
    item(listingId: string): Promise<{ id: string; title: string; price: number; stock: number | null; shop: string } | null>;
    /** The deal's id. The price is the one the buyer was shown: a changed price refuses (LISTING_CHANGED). */
    buy(userId: string, listingId: string, price: number): Promise<string>;
  };
  /** Sends a deal made in chat to the other person (shared/deal-invite.ts). Without it, the seller shares the link. */
  invite?(userId: string, deal: { id: string; shortCode: string; amount?: unknown }, phone: string, item: string): Promise<InviteChannel>;
  /**
   * Cleer asks shops for buyers (shared/shop-ask.ts): a shop that was sent a question answers here, and its answer
   * goes to the buyer. Without it, such a number is treated like any other.
   */
  shop?: Pick<ShopAskDeps, 'store' | 'mark' | 'read'>;
  /** Find a product by typing in chat (./find-flow.ts). Without it, typed requests get the usual "didn’t understand". */
  find?: FindDeps;
  /** ALL, PICKUP, DAILY ON/OFF, AVA ON/OFF, POSTS (./chat-tools.ts). Each is listed and answered only when its service is given. */
  tools?: ToolsDeps;
  /** A seller adds a shop item by sending a photo with "<name> <price>" (./photo-listing.ts). Without it, photos get the usual reply. */
  photo?: PhotoDeps;
  /** ORDER <n> / OFFER <n> <price> after SHOP, and the seller's ACCEPT / COUNTER / DECLINE (./shop-orders.ts). */
  orders?: OrderDeps;
  /** A buyer's chat deal with a seller not on Cleer: the seller is told once (shared/deal-invite.ts inviteSellerToDeal). */
  inviteSeller?(userId: string, deal: { id: string; shortCode: string; amount?: unknown }, phone: string, item: string): Promise<InviteChannel>;
  /** A buyer changes the delivery address in the chat (./new-address-flow.ts), through the app's delivery function. */
  newAddress?: NewAddressDeps;
  /**
   * Buyer chats about a shop, for that seller's inbox in the app (./shop-desk.ts): who has taken a chat over (Ava then
   * stays quiet in it), and the lines to keep. Without it, nothing is kept and Ava answers every chat.
   */
  shopChats?: { taken(threadId: string): Promise<{ sellerId: string; handle: string } | null>; note(sellerId: string, threadId: string, buyer: string, lines: ChatLine[]): Promise<void>;
    /** The buyer leaves the seller's chat (END, or STOP): Ava answers them again. */
    end?(threadId: string, sellerId: string): Promise<void> };
  now?: () => number;
}

export const ASSISTANT_ACTOR = 'system:whatsapp-assistant';
const LEAVE_STAFF_WORDS = /^menu[.! ]*$/i;
/** In-chat sign-up, for numbers with no Cleer account when WHATSAPP_SIGNUP_ENABLED is on. */
const JOIN_WORDS = /^(join|sign ?up|register|create (an |my )?account)[.! ]*$/i;
/** A shop that was asked a question and has no Cleer account only leaves that conversation by asking for the menu. */
const ASK_FOR_MENU = /^(menu|start|home|send funds)[.! ]*$/i;
const AGENT_WORDS = /^(agent|human|person|talk to (a )?(person|human|agent)|help me)[.! ]*$/i;
/** What the webhook writes in place of a photo, file or sticker (whatsapp-support.ts, termii-whatsapp.ts). */
const ATTACHMENT = /^\[(?:[a-z_]{1,30} message|Message without text) received\. /i;
const SCREENSHOT_REPLY = ['*I can’t open photos or files in this chat.*',
  'If that is a payment screenshot: I never confirm a payment from a screenshot. I only trust the bank, and I’ll tell you here the moment money arrives.',
  '', 'Need to show us something? Reply *AGENT* and a person at Cleer will help. Cleer never asks for your PIN or a code in chat.'].join('\n');
const STOP_WORDS = /^(stop|unlink|disconnect|unsubscribe)[.! ]*$/i;
/** Leaving a chat a seller took over (shop-desk.ts). */
const END_WORDS = /^(end|end chat|stop chat|leave|leave chat|exit|back to cleer|cleer)[.! ]*$/i;
const TAKE_ENDED = '*You’re no longer chatting with the shop.* Cleer is answering you again. Send *MENU* to see what you can do.';
const TAKE_HIDDEN = '🔒 *I didn’t pass that to the shop.* It looked like a code, a PIN, or a bank or card number. Never send these to a seller: Cleer never needs them in chat.\n\n'
  + 'If it was a price, write it like ₦15,000. Send *END* to stop chatting with the shop.';
const CODE = /\b([A-Z0-9]{4}-[A-Z0-9]{4}(?:-[A-Z0-9]{4})?)\b/i;
/** STOP as the prototype has it: offers and reminders off, deal messages kept. DISCONNECT is the separate, complete exit. */
const QUIET_WORDS = /^(stop|unsubscribe|stop messages)[.! ]*$/i;
const UNQUIET_WORDS = /^start[.! ]*$/i;
const QUIET_ON = ['*Offers and reminders are off.*', 'I’ll still message you here about a deal you are in. Send *START* to turn them back on.', '',
  'To disconnect this number from Cleer completely, send *DISCONNECT*. Cleer never asks for your PIN or a code in chat.'].join('\n');
const QUIET_OFF = '*Offers and reminders are back on.* Send *STOP* at any time to turn them off.';
/** Why a link just ended (store.ts): told before the new connect link. */
const LINK_ENDED: Record<'idle' | 'phone' | 'closed', string> = {
  idle: '*Please connect again*\nThis WhatsApp number hasn’t used Cleer for a while, so for your safety it’s no longer connected to a Cleer account.',
  phone: '*Please connect again*\nThe phone number on the Cleer account changed, so for your safety this WhatsApp number was disconnected from it.',
  closed: '*This WhatsApp number is no longer connected*\nThe Cleer account it was connected to is closed.',
};
const DISCONNECTED = '*WhatsApp disconnected*\nThis number is no longer connected to your Cleer account, and we won’t send updates here.\n\nSend *hi* any time to connect again.';

/** Plain-text form of a menu: used as the inbox record and for anyone who types a number instead of tapping. */
export function menuText(m: WhatsAppInteractive) {
  const options = m.kind === 'buttons' ? m.options : m.sections.flatMap(s => s.options);
  return [m.body, ...options.map((o, i) => `${i + 1}. ${o.title}${o.description ? ` (${o.description})` : ''}`)].join('\n');
}
const optionIds = (m: WhatsAppInteractive) => (m.kind === 'buttons' ? m.options : m.sections.flatMap(s => s.options)).map(o => o.id);
/** Every button message carries the Cleer header and this footer, so the chat reads like one product (RULES.whatsapp). */
export const HEADER = WA.brand;
export const FOOTER = WA.footer;
/** Whose shop a buyer is in (commerce-assistant.ts puts the seller on the shop's scope). */
const scopeSeller = (s: WaSession | null) => s?.step === 'shop_scope' && typeof s.draft?.sellerId === 'string' ? s.draft.sellerId as string : null;
const firstName = (name: string) => (name.trim().split(/\s+/)[0] ?? '').replace(/[^\p{L}'-]/gu, '').slice(0, 30);

export class WhatsAppAssistant {
  constructor(private d: AssistantDeps) {}

  private link(path: string) {
    if (!/^https:\/\/[^/]+$/.test(this.d.webBase)) throw new Error('WHATSAPP_ASSISTANT_NOT_READY');
    return new URL(path, this.d.webBase).href;
  }
  /**
   * What goes with a message: its buttons, or its Cleer card as the picture at the top of the same message (the text is
   * the caption). A card is only used on the last message of a reply: a picture takes longer to arrive than words, so a
   * card followed by another message could land after it. Button messages carry the Cleer header instead (Termii can't
   * put a picture on them), never a separate picture before them.
   */
  private rich(o: Outgoing, last: boolean) {
    if (o.interactive) return o.interactive;
    const base = this.d.mediaBase?.replace(/\/+$/, '');
    if ((!last && !o.lead) || !o.image || !base || !/^https:\/\//.test(base) || o.text.length > 1024) return undefined;
    let file: string;
    try { file = typeof o.image === 'string' ? o.image : cardFile(o.image, this.d.cardKey ?? ''); } catch { return undefined; }
    return { kind: 'image' as const, url: `${base}/${file}` };
  }

  async handle(m: Incoming): Promise<'duplicate' | 'limited' | 'staff' | 'handled'> {
    if (!(await this.d.store.claim(m.messageId))) return 'duplicate';
    if (!(await this.d.limit('waBot', m.number, WA.botMessages, WA.botWindowSec))) { await this.passToStaff(m); return 'limited'; }
    const text = m.text.trim();
    const thread = await this.d.threads.thread(m.threadId);
    // Staff are handling this chat: stay quiet unless the customer taps a Cleer option or asks for the menu by name.
    // A hand-off no team member picked up, or a team member who stopped replying, stops silencing the chat after
    // staffWaitMs, so a customer is never left with no answer at all.
    const now = (this.d.now ?? Date.now)();
    const since = (at: unknown) => now - Date.parse(String(at ?? ''));
    const staffActive = thread?.status === 'HUMAN' && !(since(thread.staffRepliedAt ?? thread.updatedAt) >= WA.staffWaitMs);
    const waiting = thread?.status === 'WAITING_HUMAN' && !!thread.assistantHandoffAt && !(since(thread.assistantHandoffAt) >= WA.staffWaitMs);
    const withStaff = staffActive || waiting;
    // STOP always works, even mid-conversation with staff: a customer must always be able to switch updates off.
    const explicit = !!m.choiceId || STOP_WORDS.test(text) || (withStaff ? LEAVE_STAFF_WORDS.test(text) : isGreeting(text));
    if (withStaff && !explicit) {
      // A greeting while nobody from the team has answered yet is answered every time, so "Hi" is never met with
      // silence: the person is told they are in the queue and given the menu button. The chat stays in the team's
      // queue until they tap it or type MENU. (The per-number message limit above still applies.)
      if (waiting && !staffActive && isGreeting(text)) {
        const queued: WhatsAppInteractive = { kind: 'buttons', header: HEADER, footer: FOOTER,
          body: `*A ${WA.brand} team member will reply here soon*\nYou’re in the queue. Tap *Main menu* or reply *MENU* to use the ${WA.brand} menu instead.`,
          options: [{ id: 'wa_menu', title: 'Main menu' }] };
        await this.d.threads.reply({ threadId: m.threadId, requestId: createHash('sha256').update(`bot:${m.messageId}:nudge`).digest('hex').slice(0, 32),
          text: menuText(queued), interactive: queued, actor: ASSISTANT_ACTOR, name: 'Cleer assistant', resolve: false });
      }
      return 'staff';
    }

    const { link, ended } = await this.currentLink(m.number);
    const out: Outgoing[] = [];
    let session: WaSession | null = await this.d.store.session(m.number);
    if (!this.d.commerce && session?.step === 'shop_scope') session = null;
    const before = session;
    let handoff = false;
    let linkedNow: string | undefined;

    // Questions Cleer sent this number for buyers and that it has not answered yet (none for nearly everyone).
    const asks: PendingAsk[] = this.d.shop && !m.choiceId && !session ? await this.d.shop.store.pending(m.number).catch(() => []) : [];

    const commerce = this.d.commerce && !m.choiceId && !m.audio && !m.photo && (!session || ['menu','shop_scope','shop_edit'].includes(session.step)) ? commerceRequest(text, session) : null;
    // A seller took this chat over in the app (shop-desk.ts): Ava stays quiet and the buyer's words go to the seller,
    // unless the buyer asks for Cleer itself (a button, STOP, START, AGENT, MENU) or for another shop.
    const take = this.d.shopChats ? await this.d.shopChats.taken(m.threadId).catch(() => null) : null;
    const at = new Date(now).toISOString();
    const say = async (words: string, i: string) => this.d.threads.reply({ threadId: m.threadId, requestId: createHash('sha256').update(`bot:${m.messageId}:${i}`).digest('hex').slice(0, 32),
      text: words, actor: ASSISTANT_ACTOR, name: 'Cleer assistant', resolve: false });
    // END (or STOP) leaves the seller's chat: the seller is told and Ava answers again. STOP then does what it always does.
    if (take && !m.choiceId && (END_WORDS.test(text) || STOP_WORDS.test(text) || QUIET_WORDS.test(text)) && this.d.shopChats?.end) {
      await this.d.shopChats.end(m.threadId, take.sellerId);
      await this.d.shopChats.note(take.sellerId, m.threadId, await this.buyerName(m, link?.userId),
        [{ who: 'ava', text: 'The buyer ended the chat with you. Ava is answering them again.', at }]).catch(() => undefined);
      if (END_WORDS.test(text)) { await say(TAKE_ENDED, 'take-end'); return 'handled'; }
    } else if (take && !m.choiceId && !STOP_WORDS.test(text) && !QUIET_WORDS.test(text) && !UNQUIET_WORDS.test(text) && !AGENT_WORDS.test(text) &&
        !ASK_FOR_MENU.test(text) && !(commerce?.kind === 'shop' && commerce.handle !== take.handle)) {
      // Never a code, PIN, bank or card number: the seller sees that something was hidden, and the buyer is warned.
      const hidden = !m.audio && sellerUnsafe(text);
      await this.d.shopChats!.note(take.sellerId, m.threadId, await this.buyerName(m, link?.userId),
        [{ who: 'buyer', text: m.audio ? '[Voice note]' : hidden ? `${HIDDEN}: the buyer sent something private, so Cleer didn’t pass it on.` : text, at }]).catch(() => undefined);
      if (hidden) await say(TAKE_HIDDEN, 'take-hidden');
      return 'handled';
    }
    // ORDER / OFFER about the shop the buyer is in: kept in that seller's chat with them.
    const shopOrder = !!scopeSeller(before) && !m.choiceId && !!this.d.orders && ['order', 'offer'].includes(orderRequest(text, before)?.kind ?? '');
    // A question "Change this item?" is only for the very next message: anything else drops it.
    if (session?.step === 'shop_edit' && !commerce) session = null;
    const payCode = !m.choiceId && this.d.payCode && (!session || session.step === 'shop_scope') ? normalizePayCode(text) : '';
    if (ended) {
      // The link stopped acting for the account just now: say why, and nothing the message asked for runs.
      out.push({ text: LINK_ENDED[ended] }, await this.connectMessage(m));
      session = null;
    } else if (payCode && validPayCode(payCode) && text.trim().length <= 12) {
      out.push({ text: await this.payCodeReply(m.number, payCode) }); session = null;
    } else if (link && this.d.store.setQuiet && !m.choiceId && (QUIET_WORDS.test(text) || UNQUIET_WORDS.test(text))) {
      const on = QUIET_WORDS.test(text);
      await this.d.store.setQuiet(m.number, on);
      // A shop that says STOP is also never sent a buyer's question again.
      if (on && this.d.shop && asks.length) await shopStopTurn(m.number, this.d.shop);
      out.push({ text: on ? QUIET_ON : QUIET_OFF });
    } else if (STOP_WORDS.test(text) || m.choiceId === 'wa_unlink_yes') {
      if (link) await this.d.store.unlinkNumber(m.number);
      session = null;
      // A number with no Cleer account that says STOP is never sent a buyer's question again.
      const shopStop = !!this.d.shop && STOP_WORDS.test(text) && (!link || asks.length > 0);
      if (shopStop) await shopStopTurn(m.number, this.d.shop!);
      out.push({ text: link ? DISCONNECTED : shopStop ? SHOP_REPLIES.stopped : 'This WhatsApp number isn’t connected to a Cleer account. Send *hi* to connect it.' });
    } else if (AGENT_WORDS.test(text) || m.choiceId === 'wa_agent') {
      handoff = true;
      out.push({ text: '*A Cleer team member will reply here*\nTell us what you need help with, and include the deal code if you have one.' });
    } else if (!m.choiceId && !m.audio && ATTACHMENT.test(text) && !(m.photo && link && this.d.photo)) {
      // A photo or file. Cleer can't open it here, and a picture of a transfer is never proof of payment (prototype v2,
      // "Menu, help and staying safe"). With the team (a reported problem) this is never reached: staff see the chat.
      out.push({ text: SCREENSHOT_REPLY });
    } else if (this.d.rider && await this.riderTurn(m.number, text, m.choiceId, session, !!link)) {
      const r = await riderChat(m.number, text, m.choiceId, session, this.d.rider);
      out.push(...r.out); session = r.session; handoff = r.handoff;
    } else if (commerce) {
      if (!(await this.d.limit('waCommerce', m.number, 40, 3600))) out.push({ text: 'Too many requests just now. Try again later or reply AGENT.' });
      else {
        const result = await this.d.commerce!(commerce, link?.userId ?? null);
        out.push(result.interactive ? { text: menuText(result.interactive), interactive: result.interactive } : { text: result.text });
        session = result.session;
        if (result.interactive) session = { ...(session ?? { step: 'menu' }), options: optionIds(result.interactive) };
        // A shop's products this buyer can buy right here (prototype v2, chat 13).
        if (result.items?.length && link && this.d.shopBuy && this.d.pay) {
          const pick: WhatsAppInteractive = { kind: 'list', body: '*Buy here in the chat?* Choose one to see the total and pay safely.', button: 'Choose', footer: FOOTER,
            sections: [{ title: 'In stock', options: result.items.slice(0, 5).map(i => ({ id: `wa_buy:${i.id}`, title: i.title.slice(0, 24), description: naira(i.price) })) }] };
          out.push({ text: menuText(pick), interactive: pick });
          session = { ...(session ?? { step: 'shop_scope' }), options: optionIds(pick) };
        }
      }
    } else if (asks.length && !JOIN_WORDS.test(text) && (plainAnswer(text) !== null || (link ? !isGreeting(text) : !ASK_FOR_MENU.test(text)))) {
      // A shop answering a buyer's question: read here, never met with the "connect your account" card.
      for (const line of await shopReplyTurn(m.number, text, asks, this.d.shop!)) out.push({ text: line });
    } else if (!link && this.d.dealOffer && CODE.test(text) && text.trim().length <= 200) {
      // A buyer with no account sends the seller's code (or the ready-made message carrying it): the deal, and where to pay.
      out.push({ text: await this.dealOfferReply(m.number, CODE.exec(text)![1].toUpperCase(), !!this.d.pay) }); session = null;
    } else if (!link && this.d.signup) {
      // Prototype v2: with sign-up in chat on, a new number's first message ("Hi Cleer") gets the welcome and its three
      // choices, not a link to go and connect an account.
      const r = await this.signup(m, text, session);
      out.push(...r.out); session = r.session; linkedNow = r.userId;
    } else if (!link) {
      out.push(await this.connectMessage(m));
      session = null;
    } else {
      const r = await this.linked(m, link.userId, text, session);
      out.push(...r.out); session = r.session; handoff = r.handoff;
    }

    if (session) await this.d.store.saveSession(m.number, session); else await this.d.store.clearSession(m.number);
    for (const [i, o] of out.entries()) {
      await this.d.threads.reply({ threadId: m.threadId, requestId: createHash('sha256').update(`bot:${m.messageId}:${i}`).digest('hex').slice(0, 32),
        text: o.interactive ? menuText(o.interactive) : o.text, interactive: this.rich(o, i === out.length - 1), actor: ASSISTANT_ACTOR, name: 'Cleer assistant', resolve: false });
    }
    await this.d.threads.setAssistantState(m.threadId, handoff ? 'WAITING_HUMAN' : 'AI', link?.userId ?? linkedNow, explicit || !!linkedNow);
    // The seller's inbox: a buyer's turn about their shop, and Ava's answer. Only shop turns, never the buyer's own menu.
    const shopSeller = commerce ? scopeSeller(session) : shopOrder ? scopeSeller(before) : null;
    if (this.d.shopChats && shopSeller && shopSeller !== link?.userId && !handoff) {
      const at = new Date(now).toISOString();
      await this.d.shopChats.note(shopSeller, m.threadId, await this.buyerName(m, link?.userId),
        [{ who: 'buyer', text, at } as ChatLine, ...out.map(o => ({ who: 'ava', text: o.interactive ? menuText(o.interactive) : o.text, at } as ChatLine))]).catch(() => undefined);
    }
    return 'handled';
  }

  /**
   * The account this number acts for, checked before anything runs: a link the number hasn't used for
   * RULES.whatsapp.linkIdleMs (the SIM may have changed hands), or whose account changed its phone or closed, ends
   * here. Otherwise the message counts as activity.
   */
  private async currentLink(number: string): Promise<{ link: WaLink | null; ended?: 'idle' | 'phone' | 'closed' }> {
    const found = this.d.store.linkStatus ? await this.d.store.linkStatus(number) : await this.d.store.link(number);
    if (!found) return { link: null };
    if ('stale' in found && found.stale) { await this.d.store.unlinkNumber(number); return { link: null, ended: 'idle' }; }
    let phone: string | undefined;
    if (this.d.account) {
      const account = await this.d.account(found.userId);
      if (!linkHolds(found, account)) {
        await this.d.store.unlinkNumber(number);
        return { link: null, ended: !account || account.accountStatus === 'CLOSED' ? 'closed' : 'phone' };
      }
      phone = account!.phoneNumber ?? '';
    }
    if (this.d.store.touchLink) await this.d.store.touchLink(number, found, phone);
    return { link: found };
  }

  /** A buyer as their seller sees them: first name and an initial, never the number. */
  private async buyerName(m: Incoming, userId?: string) {
    const first = userId && this.d.firstName ? await this.d.firstName(userId).catch(() => '') : '';
    return maskedBuyer(first || m.name);
  }

  /**
   * A rider's message: a rider button or step, the word "rider", or any message from a number with no Cleer account that
   * a seller has given an open delivery job to. A Cleer customer who is also a rider types "rider" to switch.
   */
  private async riderTurn(number: string, text: string, choiceId: string | undefined, session: WaSession | null, linked: boolean) {
    if (isRiderTurn(session, choiceId, text)) return true;
    if (linked || choiceId?.startsWith('wa_') || session?.step?.startsWith('s_')) return false;
    return !!currentJob(await this.d.rider!.jobs(number).catch(() => []));
  }

  /** The invite line goes into the "Deal created" message itself, so that message keeps its branded card (only a reply's last message has one). */
  private addLine(out: Outgoing[], { lines, sent }: { lines: Outgoing[]; sent: boolean }) {
    const last = out.at(-1);
    // The card says "We’ve sent it to the other person" only once Cleer has; otherwise "Share the deal link".
    if (sent && last?.image && typeof last.image !== 'string' && last.image.stage === 'shared') last.image = { ...last.image, stage: 'created' };
    if (!lines.length) return;
    if (last && !last.interactive) last.text = `${last.text}\n\n${lines.map(l => l.text).join('\n')}`; else out.push(...lines);
  }

  /** After a deal is made in chat: send it to the other person and say how (Svc-9 "✅ Sent to Ngozi"). */
  private async invited(userId: string, created: { id: string; shortCode: string; amount?: unknown; phone?: string; customerName?: string; role?: 'seller' | 'buyer' }, item: string): Promise<{ lines: Outgoing[]; sent: boolean }> {
    if (!created.phone) return { lines: [], sent: false };
    const who = created.customerName ?? maskedPhone(created.phone);
    // A buyer's deal goes to the seller with its own words, once (a seller not on Cleer: deal-invite.ts inviteSellerToDeal).
    if (created.role === 'buyer' && this.d.inviteSeller) {
      const channel = await this.d.inviteSeller(userId, created, created.phone, item).catch(() => 'none' as const);
      return { lines: [{ text: sellerInviteLine(channel, who) }], sent: false };
    }
    // The invite says "Cleer holds your payment", so it only goes to a customer who pays: a buyer's deal is shared by them.
    if (!this.d.invite || created.role === 'buyer') return { lines: this.d.invite ? [{ text: inviteLine('none', who, false).replace(' We couldn’t send it to them.', '') }] : [], sent: false };
    const channel = await this.d.invite(userId, created, created.phone, item).catch(() => 'none' as const);
    return { lines: [{ text: inviteLine(channel, who, true) }], sent: channel !== 'none' };
  }

  /**
   * Svc-9: a voice note is heard, read into a deal and shown back ("I heard: … Is that right?"). Yes makes the deal
   * through the create flow (its payout account, if there are several, is asked first); "say it again" waits for another
   * note; "type it instead" opens the typed flow with what was heard filled in.
   */
  private async voiceTurn(m: Incoming, userId: string, session: WaSession | null, choice: string | undefined) {
    const out: Outgoing[] = [];
    const now = (this.d.now ?? Date.now)();
    const deps: CreateDeps = { ...this.d.create!, webBase: this.d.webBase, ownNumber: m.number, now: this.d.now ?? Date.now };
    const asReply = (r: Outgoing): Outgoing => r.interactive ? { text: menuText(r.interactive), interactive: r.interactive } : { text: r.text, image: r.image };
    const fromCreate = (r: Awaited<ReturnType<typeof createStep>>) => {
      out.push(...r.replies.map(asReply));
      const last = r.replies.at(-1)?.interactive;
      return r.next ? { step: r.next.step, draft: r.next.draft, options: last ? optionIds(last) : undefined } as WaSession : null;
    };
    if (m.audio) {
      let heard: { text: string; unsure: boolean };
      try {
        const file = await this.d.voice!.fetchAudio(m.audio);
        heard = await this.d.voice!.hear(file.bytes, file.mime, userId);
      } catch (e: any) {
        const [code, message] = String(e?.message ?? '').split('|');
        out.push({ text: message && message.length < 160 ? message : code === 'AUDIO_TOO_LONG' ? 'That voice note is too long. Keep it under a minute.' : 'I couldn’t listen to that voice note. Try again, or type *menu* and start the deal by typing.' });
        return { out, session, handoff: false };
      }
      if (!heard.text) {
        out.push({ text: 'I couldn’t hear anything in that voice note. Try again somewhere quieter, and say the customer’s name, what it is, the price, the day and their number.' });
        return { out, session, handoff: false };
      }
      const today = new Date(now + 3_600_000).toISOString().slice(0, 10);
      const fields = await dealFromWords(heard.text, today, this.d.voice!.extract);
      if (fields.phone === m.number) fields.phone = null;
      const reply = heardMessage(fields, heard.unsure);
      out.push(asReply(reply));
      return { out, session: { step: 'v_confirm', draft: draftFromVoice(fields, now), options: reply.interactive ? optionIds(reply.interactive) : undefined } as WaSession, handoff: false };
    }
    const draft = { ...(session?.draft ?? {}) } as any;
    if (choice === 'wa_v_again') {
      out.push({ text: 'OK. Send another voice note with the customer’s name, what it is, the price, the day it’s ready and their number.' });
      return { out, session: { step: 'v_confirm', draft }, handoff: false };
    }
    if (choice === 'wa_v_type') {
      return { out, session: fromCreate(createPrompt(draft.description ? 'c_amount' : 'c_desc', { ...draft, role: 'seller' }, deps)), handoff: false };
    }
    // Yes: only with everything a deal needs.
    if (missing({ customerName: draft.customerName ?? null, description: draft.description ?? null, amount: draft.amount ?? null, readyDate: draft.readyDate ?? null, category: draft.category ?? null, phone: draft.phone ?? null }).length) {
      out.push({ text: 'Something is still missing. Send another voice note, or tap *Type it instead*.' });
      return { out, session, handoff: false };
    }
    const payouts = await this.d.create!.payouts(userId);
    if (payouts.length !== 1) return { out, session: fromCreate(createPrompt('c_payout', draft, deps, payouts)), handoff: false };
    draft.payout = { accountNumber: payouts[0].accountNumber, bankCode: payouts[0].bankCode, bankName: payouts[0].bankName, accountName: payouts[0].accountName };
    const r = await createStep({ step: 'c_confirm', draft }, '', 'wa_c_create', userId, deps);
    const next = fromCreate(r);
    if (r.created) this.addLine(out, await this.invited(userId, r.created, draft.description ?? ''));
    return { out, session: r.created ? null : next, handoff: false };
  }

  /** The assistant could not answer (too many messages, or it failed): queue the chat for staff and say so once. */
  async passToStaff(m: Pick<Incoming, 'messageId' | 'threadId'>) {
    const thread = await this.d.threads.thread(m.threadId);
    if (!thread || thread.status === 'HUMAN' || (thread.status === 'WAITING_HUMAN' && thread.assistantHandoffAt)) return;
    await this.d.threads.setAssistantState(m.threadId, 'WAITING_HUMAN');
    await this.d.threads.reply({ threadId: m.threadId, requestId: createHash('sha256').update(`bot:${m.messageId}:staff`).digest('hex').slice(0, 32),
      text: 'Thanks for your message. A Cleer team member will reply right here as soon as possible.', actor: ASSISTANT_ACTOR, name: 'Cleer assistant', resolve: false });
  }

  /** Right after the customer taps Connect in Cleer: confirm on WhatsApp and show the menu. */
  async welcome(threadId: string, number: string, userId: string, _name: string, at = Date.now()) {
    const thread = await this.d.threads.thread(threadId);
    if (!thread || thread.channelAddress !== number) return 'no-thread';
    const menu: WhatsAppInteractive = { ...this.menu(''), body: ['✅ *WhatsApp connected*',
      'This number is now connected to your Cleer account.', '',
      'What would you like to do?', '',
      '🔒 _Paying and releasing money always opens Cleer. We never ask for your PIN or card details in chat._'].join('\n') };
    await this.d.store.saveSession(number, { step: 'menu', options: optionIds(menu) });
    const messages: Outgoing[] = [{ text: menuText(menu), interactive: menu }];
    for (const [i, o] of messages.entries()) {
      await this.d.threads.reply({ threadId, requestId: createHash('sha256').update(`linked:${number}:${userId}:${Math.floor(at / 60000)}:${i}`).digest('hex').slice(0, 32),
        text: o.text, interactive: o.interactive, actor: ASSISTANT_ACTOR, name: 'Cleer assistant', resolve: false });
    }
    await this.d.threads.setAssistantState(threadId, 'AI', userId, true);
    return 'welcomed';
  }

  /**
   * After the PIN page released a payment: say so in the chat, under the "Payment released" card with the tracker at its
   * last step. A WhatsApp message can't carry both a picture and buttons, so the card's words list the menu to reply to
   * by number; without cards (no media base), the words come with the menu's buttons as before.
   */
  async released(threadId: string, number: string, deal: Row) {
    const thread = await this.d.threads.thread(threadId);
    if (!thread || thread.channelAddress !== number) return 'no-thread';
    const said = [`✅ *Payment released · ${deal.shortCode}*`,
      `You confirmed delivery, so Cleer is now paying the seller ${naira(deal.amount)}. Thanks for using Cleer.`,
      ...(this.d.rate ? ['How was it? Once the seller is paid, reply *RATE* and a number from 1 to 5, like *RATE 5*.'] : [])];
    const requestId = createHash('sha256').update(`released:${deal.id}`).digest('hex').slice(0, 32);
    const main = this.menu('');
    const choices = main.kind === 'buttons' ? main.options : [];
    const card: Outgoing = { image: { stage: 'released', amount: deal.amount },
      text: [...said, '', `What next? Reply ${choices.map((o, i) => `*${i + 1}* for ${o.title}`).join(', ').replace(/, ([^,]*)$/, ' or $1')}.`].join('\n') };
    const picture = this.rich(card, true);
    if (picture) {
      // The typed numbers answer as the menu's buttons would.
      await this.d.store.saveSession(number, { step: 'menu', options: optionIds(main) });
      await this.d.threads.reply({ threadId, requestId, text: card.text, interactive: picture, actor: ASSISTANT_ACTOR, name: 'Cleer assistant', resolve: false });
      return 'sent';
    }
    const menu: WhatsAppInteractive = { ...this.menu(''), body: [...said, '', 'What would you like to do next?'].join('\n') };
    await this.d.store.saveSession(number, { step: 'menu', options: optionIds(menu) });
    await this.d.threads.reply({ threadId, requestId, text: menuText(menu), interactive: menu, actor: ASSISTANT_ACTOR, name: 'Cleer assistant', resolve: false });
    return 'sent';
  }

  /** A number with no Cleer account: create one in chat, or connect an existing account. */
  /** The same page the code opens in the app, from Cleer's own site, with the usual warning. 20 lookups an hour. */
  private async payCodeReply(number: string, code: string): Promise<string> {
    if (!(await this.d.limit('waPayCode', number, WA.payCodesPerHour, 3600))) return 'Too many codes for now. Try again in an hour, or open the Cleer app and tap *Pay a code*.';
    let found: { title: string; seller: string; url: string } | null = null;
    try { found = await this.d.payCode!(code); } catch { found = null; }
    const site = /^https:\/\/[^/]+$/.test(this.d.webBase) ? this.d.webBase : '';
    if (!found || !site || !found.url.startsWith(`${site}/`)) return `We couldn’t find an open pay code *${code}*. Check it against the video or picture${site ? `, and only ever pay on ${site.replace(/^https:\/\//, '')}` : ''}.`;
    return `*${found.title}* from *${found.seller}*\nPay safely here: ${found.url}\n\nYour money is held safely until you confirm you got it. Cleer never asks for your PIN or a code in chat.`;
  }

  /** What a buyer is told about a seller's deal before paying, and the one place to pay. */
  private async dealOfferReply(number: string, code: string, canJoin = false): Promise<string> {
    const none = `We couldn’t find an open deal *${code}*. Check the code with the seller. Only ever pay on ${this.d.webBase.replace(/^https:\/\//, '')}.`;
    if (!(await this.d.limit('waDealOffer', number, 10, 3600))) return 'Too many lookups just now. Try again later, or reply *AGENT*.';
    const offer = await this.d.dealOffer!(code).catch(() => null);
    const site = /^https:\/\/[^/]+$/.test(this.d.webBase) ? this.d.webBase : '';
    if (!offer || !site || !offer.url.startsWith(`${site}/`)) return none;
    return [`*Hi, this is ${WA.brand}.*`,
      `${offer.seller || 'The seller'}${offer.verified ? ' (ID verified)' : ''} is selling: *${offer.item}* · ${naira(offer.amount)}.`,
      'You see it before the seller is paid: your money is held until you receive it and check it.', '',
      '*Agree and pay safely here:*', offer.url, '',
      '_No app needed. You do not need to send a screenshot: the bank tells us when you pay. We never ask for your PIN or a code in chat._',
      ...(canJoin ? ['', 'Rather pay right here in WhatsApp? Send *hi* to join Cleer (once, about 2 minutes), then send this code again.'] : [])].join('\n');
  }

  /** For a buyer with a Cleer account: the same offer with one button, *Agree and pay*, that stays in the chat. */
  private async dealOfferCard(number: string, code: string): Promise<Outgoing> {
    const text = await this.dealOfferReply(number, code);
    if (!this.d.pay || !text.startsWith('*Hi, this is')) return { text };
    const body = [...text.split('\n').slice(1, 3), '', 'Tap *Agree and pay* for a bank account number right here. Card or USSD: tap *Pay on Cleer*.'].join('\n');
    const card: WhatsAppInteractive = { kind: 'buttons', header: HEADER, body, footer: FOOTER,
      options: [{ id: `wa_offer:${code}`, title: 'Agree and pay' }, { id: `wa_offerlink:${code}`, title: 'Pay on Cleer' }, { id: 'wa_menu', title: 'Not now' }] };
    return { text: menuText(card), interactive: card };
  }

  private async signup(m: Incoming, text: string, session: WaSession | null): Promise<{ out: Outgoing[]; session: WaSession | null; userId?: string }> {
    // A typed number picks from the buttons last shown, for anyone who can't or doesn't tap.
    const typed = /^\d$/.test(text.trim()) && session?.step !== 's_code' ? session?.options?.[Number(text.trim()) - 1] : undefined;
    const choice = m.choiceId ?? typed;
    const inFlow = session?.step?.startsWith('s_') && (!choice || choice.startsWith('wa_s_')) && !(isMenuWord(text) && !choice) && !JOIN_WORDS.test(text);
    const deps: SignupDeps = { ...this.d.signup!, webBase: this.d.webBase, phone: m.number };
    let r;
    try {
      // JOIN starts straight at "Create my account" (the welcome card says to reply JOIN).
      r = inFlow ? await signupStep(session!.step, session!.draft ?? {}, text, choice, deps)
        : choice?.startsWith('wa_s_') ? await signupStep('s_intro', {}, text, choice, deps)
        : JOIN_WORDS.test(text) ? await signupStep('s_intro', {}, '', 'wa_s_new', deps) : signupWelcome();
    } catch (e: any) {
      // A refusal with words for the customer ("CODE|message") is shown; anything else goes to staff as usual.
      const [, message] = String(e?.message ?? '').split('|');
      if (!message || message.length > 200) throw e;
      return { out: [{ text: message }], session };
    }
    const out: Outgoing[] = r.replies.map(x => x.interactive ? { text: menuText(x.interactive), interactive: x.interactive, image: x.image } : x);
    if (r.connect) out.push(await this.connectMessage(m));
    if (r.userId) {
      await this.d.store.linkNumber(m.number, r.userId);
      // Prototype v2: the number is confirmed, and the next thing is the ID check. The NIN or BVN and the face check
      // go on Cleer's own page (never in chat); until then the account can look around but cannot pay or be paid.
      const forWhat = r.want === 'sell' ? 'before you can sell' : r.want === 'pay' ? 'before you can pay a seller' : 'before any money moves';
      const menu: WhatsAppInteractive = { ...this.menu(''), body: ['✅ *Number confirmed*',
        'Your Cleer account is on this WhatsApp number.', '',
        `*Next: confirm who you are*, ${forWhat}. Once only, about 2 minutes.`,
        ...(await this.idLines(m.number, r.userId)), '',
        '🔒 _We never ask for your NIN, BVN, PIN or card details in chat._'].join('\n') };
      out.push({ text: menuText(menu), interactive: menu });
      return { out, session: { step: 'menu', options: optionIds(menu) }, userId: r.userId };
    }
    const last = r.replies.at(-1)?.interactive;
    return { out, session: r.next ? { step: r.next.step, draft: r.next.draft, options: last ? optionIds(last) : undefined } : null };
  }

  /** The lines that lead to the ID check: a one-time link to Cleer's ID page, or the app when that page is off. */
  private async idLines(number: string, userId: string): Promise<string[]> {
    if (this.d.pinPage && this.d.store.newPinToken && await this.d.limit('waIdLink', number, 5, 3600)) {
      const token = await this.d.store.newPinToken(number, userId, 'identity', '', ID_TOKEN_TTL_SEC);
      return ['Your NIN or BVN and a quick face check go on Cleer’s secure page, never in this chat:', this.link(`/w/pin/${token}`),
        '_This link is yours alone and works for 30 minutes. Reply *ID* for a new one._'];
    }
    return ['Your NIN or BVN and a quick face check go on Cleer’s secure page, never in this chat:', this.link('/login'),
      'There, tap *Forgot password* to set a password for this number, then *Verify your identity*.'];
  }

  /** The ID page confirmed who this is: say so in the chat and show the menu (prototype: "Matched. You are verified, Tunde."). */
  /** After the secure page added another bank account: say so in the chat, where the link was sent. */
  async bankAdded(threadId: string, number: string, account: { bankName: string; accountNumber: string }, at = Date.now()) {
    const thread = await this.d.threads.thread(threadId);
    if (!thread || thread.channelAddress !== number) return 'no-thread';
    await this.d.threads.reply({ threadId, requestId: createHash('sha256').update(`bank:${number}:${account.accountNumber}:${Math.floor(at / 60000)}`).digest('hex').slice(0, 32),
      text: [`✅ *Bank account added: ${account.bankName} · ending ${account.accountNumber.slice(-4)}*`, 'New sales you create here are paid into it. Sales already created keep the account they were made with.', '',
        'Send *SELL* to sell, or *MENU*.'].join('\n'),
      actor: ASSISTANT_ACTOR, name: 'Cleer assistant', resolve: false });
    return 'told';
  }

  async verified(threadId: string, number: string, name: string, at = Date.now()) {
    const thread = await this.d.threads.thread(threadId);
    if (!thread || thread.channelAddress !== number) return 'no-thread';
    const hello = firstName(name);
    const head = [`✅ *Matched. You are verified${hello ? `, ${hello}` : ''}.*`, `You can pay and be paid up to ₦${RULES.limits.NIN.toLocaleString('en-NG')} a day.`];
    const id = createHash('sha256').update(`verified:${number}:${Math.floor(at / 60000)}`).digest('hex').slice(0, 32);
    // Prototype v2: straight on to where a seller is paid. Anyone who only wants to buy sends MENU.
    if (this.d.bank) {
      const ask = bankStart('*Next: where should I pay you?*');
      await this.d.store.saveSession(number, { step: ask.next!.step, draft: ask.next!.draft });
      await this.d.threads.reply({ threadId, requestId: id, text: [...head, '', ask.replies[0].text.replace('Reply CANCEL to stop.', 'Only buying? Send MENU.')].join('\n'),
        actor: ASSISTANT_ACTOR, name: 'Cleer assistant', resolve: false });
      return 'told';
    }
    const menu: WhatsAppInteractive = { ...this.menu(''), body: [...head, '', 'What would you like to do?'].join('\n') };
    await this.d.store.saveSession(number, { step: 'menu', options: optionIds(menu) });
    await this.d.threads.reply({ threadId, requestId: id, text: menuText(menu), interactive: menu, actor: ASSISTANT_ACTOR, name: 'Cleer assistant', resolve: false });
    return 'told';
  }

  private async connectMessage(m: Incoming): Promise<Outgoing> {
    if (!(await this.d.limit('waLinkToken', m.number, WA.connectLinksPerHour, 3600))) {
      return { text: 'We’ve already sent you a connect link. Please use the latest one, or try again in an hour.\n\nReply *AGENT* to chat with the Cleer team.' };
    }
    const token = await this.d.store.newLinkToken(m.number);
    // WA-Chat-Welcome: one message, the Cleer card at the top and the words as its caption.
    return { image: WA.cards.welcome, text: [`*Welcome to ${WA.brand}*`,
      `Buy and sell with anyone, safely. The payment is held safely until the buyer confirms delivery.`, '',
      `Connect your ${WA.brand} account to check your deals, start new ones and get updates right here.`, '',
      '*Connect your account:*', this.link(`/w/${token}`), '',
      `New to ${WA.brand}? The same link lets you sign up${this.d.signup ? ', or reply *JOIN* to sign up right here' : ''}.`,
      '_Link valid for 15 minutes · Reply AGENT for help_'].join('\n') };
  }

  private menu(name: string): WhatsAppInteractive {
    const hello = firstName(name);
    return { kind: 'buttons', header: HEADER, body: `${hello ? `Hi ${hello}, w` : 'W'}hat would you like to do?`, footer: FOOTER,
      options: [{ id: 'wa_deals', title: 'My deals' }, { id: 'wa_start', title: 'Start a deal' }, { id: 'wa_more', title: 'More' }] };
  }
  private more(): WhatsAppInteractive {
    return { kind: 'list', body: '*More options*\nChoose what you need.', button: 'See options', footer: FOOTER, sections: [{ title: WA.brand, options: [
      ...(this.d.create ? [{ id: 'wa_sell', title: 'Sell something', description: 'Free to sell · paid on the code' }] : []),
      ...(this.d.bank ? [{ id: 'wa_bank', title: 'Bank account', description: 'Where Cleer pays you' }] : []),
      { id: 'wa_pick:pay', title: 'Pay for a deal', description: 'Pay safely through Cleer' }, { id: 'wa_pick:release', title: 'Confirm delivery', description: 'Release the payment to the seller' },
      { id: 'wa_pick:problem', title: 'Report a problem', description: 'We pause the payment and help' }, { id: 'wa_pick:receipt', title: 'Receipts', description: 'Get a receipt for a deal' },
      ...(this.d.find ? [{ id: 'wa_find', title: 'Find a product', description: 'Search shops on Cleer' }] : []),
      ...(this.d.commerce ? [{ id: 'wa_sh_menu', title: 'Your shop', description: 'Open a shop, products, posts' }] : []),
      { id: 'wa_agent', title: 'Talk to the Cleer team', description: 'A person replies here' }, { id: 'wa_unlink', title: 'Disconnect WhatsApp', description: 'Stop using Cleer on this number' } ] }] };
  }

  /** The shop chats (prototype v2, chats 12, 13, 15, 16): open a shop, add products, the shop menu, buy, posts. */
  private async shopTurn(m: Incoming, userId: string, text: string, session: WaSession | null, choice: string | undefined, idle: boolean) {
    const t = text.trim();
    const done = (r: ShopResult) => {
      const last = r.replies.at(-1)?.interactive;
      return { out: r.replies.map(x => x.interactive ? { text: menuText(x.interactive), interactive: x.interactive } : { text: x.text }),
        session: r.next ? { step: r.next.step, draft: r.next.draft, options: last ? optionIds(last) : undefined } as WaSession : null, handoff: false };
    };
    const f = this.d.shopFlow;
    if (f) {
      const inFlow = !!session?.step?.startsWith('o_') && (!choice || choice.startsWith('wa_o_'));
      if (inFlow) return done(await shopStep(session!.step, session!.draft ?? {}, text, choice, userId, f));
      if (choice === 'wa_o_start' || (!choice && idle && OPEN_SHOP.test(t))) return done(await shopStart(userId, f));
      if (choice === 'wa_o_add' || (!choice && idle && ADD_PRODUCT.test(t))) return done(await addStart(userId, f));
      if (choice === 'wa_o_open' || (!choice && idle && /^(open my shop|go live|publish (my )?shop)[.! ]*$/i.test(t))) return done(await openShop(userId, f));
      if (choice === 'wa_sh_share') {
        const shop = await f.mine(userId);
        if (!shop) return done(await shopStart(userId, f));
        if (shop.status !== 'LIVE') return { out: [{ text: 'Your shop isn’t open yet. Send *OPEN MY SHOP* first, then share it.' }], session: null, handoff: false };
        return done({ replies: shopOpened(shop, f, true), next: null });
      }
    }
    if (choice === 'wa_sh_menu' && this.d.commerce) {
      const r = await this.d.commerce({ kind: 'shopMenu' }, userId);
      return { out: [r.interactive ? { text: menuText(r.interactive), interactive: r.interactive } : { text: r.text }],
        session: r.interactive ? { step: 'menu', options: optionIds(r.interactive) } : null, handoff: false };
    }
    if (choice === 'wa_sh_change') return { out: [{ text: '*Tell me what changed*\nPlain words work, for example:\n• *white sneakers sold out*\n• *white sneakers 5 left*\n• *canvas bag now 17000*\nI’ll ask before changing anything.' }], session: null, handoff: false };
    if (this.d.commerce && ['wa_sh_low', 'wa_sh_report', 'wa_sh_pause', 'wa_sh_resume'].includes(choice ?? '')) {
      const kinds = { wa_sh_low: 'stock', wa_sh_report: 'report', wa_sh_pause: 'avaPause', wa_sh_resume: 'avaResume' } as const;
      const r = await this.d.commerce({ kind: kinds[choice as keyof typeof kinds] }, userId);
      return { out: [{ text: r.text }], session: null, handoff: false };
    }
    if (choice === 'wa_sh_invite') {
      if (!this.d.inviteCode) return { out: [{ text: 'Inviting sellers from the chat isn’t available yet. Open Referrals in the Cleer app for your link.' }], session: null, handoff: false };
      const code = await this.d.inviteCode(userId);
      return { out: inviteSellerMessages(this.link(`/r/${encodeURIComponent(code)}`)), session: null, handoff: false };
    }
    if (choice === 'wa_sh_post') return { out: [{ text: '*Write a post*\nSend *POST* and the item, for example *POST canvas bag*. I’ll write it, and you approve it before anything is shared.' }], session: null, handoff: false };
    // A drafted post: approve it (it comes as a message to forward to Status), another wording, or no.
    if (session?.step === 'promo_draft' && ['wa_pr_ok', 'wa_pr_alt', 'wa_pr_no'].includes(choice ?? '')) {
      const posts = Array.isArray(session.draft?.posts) ? session.draft!.posts as string[] : [];
      const i = Number(session.draft?.i) || 0;
      if (!posts.length || choice === 'wa_pr_no') return { out: [{ text: 'Okay, nothing was posted.' }], session: null, handoff: false };
      if (choice === 'wa_pr_alt') {
        const n = (i + 1) % posts.length, card = promoButtons(posts[n]);
        return { out: [{ text: menuText(card), interactive: card }], session: { step: 'promo_draft', draft: { posts, i: n }, options: optionIds(card) }, handoff: false };
      }
      return { out: [{ text: '*Approved.* Forward the next message to *My status*, or to the chats you choose: long-press it, then tap Forward.' }, { text: posts[i] }], session: null, handoff: false };
    }
    // Buying a shop's product in the chat: the item and its total, then agree and pay by transfer (pay-flow.ts).
    const buy = /^wa_buy(ok)?:([A-Za-z0-9-]{1,100})(?::(\d{1,12}(?:\.\d{1,2})?))?$/.exec(choice ?? '');
    if (buy && this.d.shopBuy && this.d.pay) {
      const item = await this.d.shopBuy.item(buy[2]).catch(() => null);
      if (!item) return { out: [{ text: 'That item isn’t available any more. Send *MENU* to start again.' }], session: null, handoff: false };
      if (!buy[1]) {
        const body = [`*${item.title}* from *${item.shop}*`, `${naira(item.price)}${item.stock != null ? ` · ${item.stock} left` : ''}`, '',
          'Buy at this price? You’ll see the exact total before you pay, and your money is held safely until you get it.'].join('\n');
        const card: WhatsAppInteractive = { kind: 'buttons', body, footer: FOOTER, options: [
          { id: `wa_buyok:${item.id}:${item.price}`, title: `Buy · ${naira(item.price)}`.slice(0, 20) }, { id: 'wa_menu', title: 'Not now' }] };
        return { out: [{ text: menuText(card), interactive: card }], session: { step: 'menu', options: optionIds(card) }, handoff: false };
      }
      if (!(await this.d.limit('waShopBuy', userId, 10, 3600))) return { out: [{ text: 'Too many orders started just now. Try again in an hour, or reply *AGENT*.' }], session: null, handoff: false };
      let dealId = '';
      try { dealId = await this.d.shopBuy.buy(userId, item.id, Number(buy[3])); }
      catch (e: any) {
        const r = /^([A-Z_]+)\|([\s\S]{1,300})$/.exec(String(e?.message ?? ''));
        const said = r?.[1] === 'LISTING_CHANGED' ? 'The price changed a moment ago. Look at the shop again before you buy.' : r && r[2] !== r[1] ? r[2] : 'I couldn’t start that order. Try again, or reply *AGENT*.';
        return { out: [{ text: said }], session: null, handoff: false };
      }
      const deal = await this.d.pay.deal(dealId);
      if (!deal?.shortCode) return { out: [{ text: `Your order is started. Open it on Cleer to pay: ${this.link('/agreements/details/' + dealId)}` }], session: null, handoff: false };
      const deps: PayDeps = { ...this.d.pay, limit: this.d.limit, webBase: this.d.webBase, now: this.d.now };
      const r = await payInChat(userId, String(deal.shortCode), deps, dealId);
      const last = r.replies.at(-1)?.interactive;
      return { out: r.replies.map(x => x.interactive ? { text: menuText(x.interactive), interactive: x.interactive } : x),
        session: r.next ? { step: r.next.step, draft: r.next.draft, options: last ? optionIds(last) : undefined } : null, handoff: false };
    }
    return null;
  }

  private async linked(m: Incoming, userId: string, text: string, session: WaSession | null) {
    if (session?.draft?.textDraftOwner && (session.draft.textDraftOwner !== userId || !this.d.sellerText)) session = null;
    const out: Outgoing[] = [];
    let next: WaSession | null = null, handoff = false;
    const show = (i: WhatsAppInteractive, extra: Partial<WaSession> = {}) => { out.push({ text: menuText(i), interactive: i }); next = { step: 'menu', options: optionIds(i), ...extra }; };
    // A typed number picks from the last menu, for anyone who can't or doesn't tap.
    let choice = m.choiceId;
    if (!choice && /^\d{1,2}$/.test(text) && session?.options?.[Number(text) - 1]) choice = session.options[Number(text) - 1];
    const idle = !session || session.step === 'menu' || session.step === 'shop_scope';
    // A new delivery address: the buyer's typed address, then YES (new-address-flow.ts). First, so no other flow reads the address.
    if (this.d.newAddress) {
      const r = await newAddressTurn(text, choice, session, userId, m.number, this.d.newAddress, p => this.link(p));
      if (r) return { out: r.out.map(o => o.interactive ? { text: menuText(o.interactive), interactive: o.interactive } : o), session: r.session ? { ...r.session, options: r.session.options } as WaSession : null, handoff };
      if (session?.step === 'na_addr' || session?.step === 'na_confirm') session = null;
    }
    // The chat shop flow (OPEN MY SHOP, add product, shop menu) goes first, so its own steps keep their photos and replies.
    const shopped = await this.shopTurn(m, userId, text, session, choice, idle);
    if (shopped) return shopped;
    // A seller's photo with "<name> <price>": a shop item, shown back and published on YES (photo-listing.ts).
    if (m.photo && this.d.photo) {
      const r = await photoTurn(m.photo, userId, { ...this.d.photo, now: this.d.now ?? this.d.photo.now });
      return { out: [{ text: r.text }], session: r.session, handoff: false };
    }
    if (session?.step === 'l_confirm' && this.d.photo && !choice) {
      const r = await photoConfirm(text, userId, session, { ...this.d.photo, now: this.d.now ?? this.d.photo.now });
      if (r) return { out: [{ text: r.text }], session: r.session, handoff: false };
      session = null;
    }
    // ORDER / OFFER after SHOP, and answers to an offer (shop-orders.ts).
    const order = this.d.orders && !choice && (idle || session?.step === 'ord_confirm') ? orderRequest(text, session) : null;
    if (order) {
      const r = await orderTurn(order, userId, m.number, m.messageId, session, { ...this.d.orders!, now: this.d.now ?? this.d.orders!.now });
      return { out: [{ text: r.text }], session: r.session, handoff: false };
    }
    if (session?.step === 'ord_confirm') session = null;
    // ALL, PICKUP, DAILY ON/OFF, AVA ON/OFF, POSTS, APPROVE/SKIP (chat-tools.ts).
    const tool = !choice && (idle || !session) ? toolsRequest(text) : null;
    if (tool && (tool.kind === 'index' || this.d.tools)) {
      const r = await toolsTurn(tool, userId, session, this.features(), (this.d.now ?? Date.now)());
      return { out: [{ text: r.text }], session: r.session, handoff: false };
    }
    // "RATE 5" (prototype v2: "How was it, 1 to 5?"): the newest finished deal, rated with the app's own rule.
    const stars = !choice && idle && this.d.rate ? /^(?:rate\s*([1-5])|([1-5])\s*stars?)[.! ]*$/i.exec(text.trim()) : null;
    if (stars) {
      const n = Number(stars[1] ?? stars[2]);
      const done = (await this.d.deals(userId)).filter(a => a.status === 'RELEASED' || a.status === 'PROCESSING_RELEASE')
        .sort((x, y) => String(y.updatedAt ?? y.createdAt).localeCompare(String(x.updatedAt ?? x.createdAt)))[0];
      if (!done) return { out: [{ text: 'You have no finished deal to rate yet. You can rate a deal once it is delivered and the seller is paid.' }], session, handoff: false };
      try {
        await this.d.rate!(userId, done.id, n);
        return { out: [{ text: `⭐ *Thank you.* You gave ${n} out of 5 for *${done.shortCode}*. Ratings help everyone on Cleer choose who to deal with.` }], session, handoff: false };
      } catch (e: any) {
        const m = /^([A-Z_]+)\|(.{1,200})$/s.exec(String(e?.message ?? ''));
        const said = m && done.status === 'PROCESSING_RELEASE' && m[1] === 'NOT_ALLOWED' ? `Nearly there: the seller is being paid for *${done.shortCode}* right now. Send *RATE ${n}* again in a few minutes.`
          : m ? m[2] : 'I couldn’t save your rating just now. Try again in a minute.';
        return { out: [{ text: said }], session, handoff: false };
      }
    }
    // A seller's offer the buyer was just shown: agree and pay by transfer in the chat, or the link to Cleer's page.
    const offered = /^wa_offer(link)?:([A-Z0-9]{4}-[A-Z0-9]{4}(?:-[A-Z0-9]{4})?)$/.exec(choice ?? '');
    if (offered && offered[1]) return { out: [{ text: `Pay by card, USSD or transfer on Cleer:\n${this.d.webBase}/a/${offered[2]}` }], session: null, handoff: false };
    // Agree and pay (pay-flow.ts): the tap, then the buyer's delivery address and courier where the sale needs them.
    const paying = !!session?.step?.startsWith('p_') && (!choice || choice.startsWith('wa_p_'));
    if (this.d.pay && ((offered && !offered[1]) || paying)) {
      const deps: PayDeps = { ...this.d.pay, limit: this.d.limit, webBase: this.d.webBase, now: this.d.now };
      const r: PayResult = paying ? await payStep(session!.step, session!.draft ?? {}, text, choice, userId, m.number, deps) : await payInChat(userId, offered![2], deps);
      const last = r.replies.at(-1)?.interactive;
      return { out: r.replies.map(x => x.interactive ? { text: menuText(x.interactive), interactive: x.interactive } : x),
        session: r.next ? { step: r.next.step, draft: r.next.draft, options: last ? optionIds(last) : undefined } : null, handoff: false };
    }
    if (!choice && idle && this.d.sellerText) choice = transactionMenuRequest(text);
    if (!choice && idle && /^(cancel (my )?order|i want to cancel|cancel (my )?deal)[.! ]*$/i.test(text.trim())) choice = 'wa_pick:askcancel';
    if (!choice && idle && /^(i can(no|’|')?t send( it| this)?|can(no|’|')?t send)[.! ]*$/i.test(text.trim())) choice = 'wa_pick:cantsend';
    const typedCode = !choice ? CODE.exec(text)?.[1]?.toUpperCase() : undefined;

    if (!choice && typedCode) {
      const deal = (await this.d.deals(userId)).find(a => a.shortCode === typedCode);
      if (deal) choice = `wa_deal:${deal.id}`;
      // Not one of their own deals: a seller's code someone forwarded to them.
      else if (idle && this.d.dealOffer) {
        const card = await this.dealOfferCard(m.number, typedCode);
        return { out: [card], session: card.interactive ? { step: 'menu', options: optionIds(card.interactive) } : session, handoff: false };
      }
    }
    // In the middle of "Start a deal" the person is typing answers, so only the short exact words leave it.
    const answering = !!session?.step?.startsWith('c_');
    // "ID" (or VERIFY) at any quiet moment: a fresh one-time link to the ID page.
    if (!choice && !answering && /^(id|verify|verify me|verify my id)[.! ]*$/i.test(text.trim())) {
      return { out: [{ text: ['*Confirm who you are*', 'Once only, about 2 minutes. Have your NIN ready. No NIN? Use your BVN.', '',
        ...(await this.idLines(m.number, userId)), '', '🔒 _We never ask for your NIN, BVN, PIN or card details in chat._'].join('\n') }], session, handoff: false };
    }
    const greeting = !choice && (answering ? isMenuWord(text) : isGreeting(text));
    if (greeting) choice = 'wa_menu';

    // Svc-9: a voice note starts a deal; its "Is that right?" buttons answer it.
    if (this.d.voice && this.d.create && (m.audio || (session?.step === 'v_confirm' && choice?.startsWith('wa_v_')))) {
      return this.voiceTurn(m, userId, session, choice);
    }

    // A plain-language sale makes a draft, never a payment. Explicit category, fee, delivery and final review
    // stay in the existing conversation, and the server still creates the agreement as the linked customer.
    if (idle && !choice && this.d.sellerText && this.d.create && sellerOrderRequest(text)) {
      if (!(await this.d.limit('waSellerDraft', m.number, 20, 3600))) return {
        out: [{ text: 'You’ve started many drafts. Reply MENU to use the regular deal form, or try again later.' }], session: null, handoff: false };
      const now = this.d.now ?? Date.now;
      const today = new Date(now() + 3_600_000).toISOString().slice(0, 10);
      let fields: Awaited<ReturnType<typeof dealFromWords>> | undefined;
      try { fields = await this.d.sellerText(text, today); } catch { /* guided flow below */ }
      const draft: Draft = { role: 'seller', textDraftId: randomBytes(12).toString('hex'), textDraftOwner: userId,
        description: fields?.description ?? undefined, amount: fields?.amount ?? undefined,
        phone: fields?.phone && fields.phone !== m.number ? fields.phone : undefined,
        customerName: fields?.customerName ?? undefined };
      const deps: CreateDeps = { ...this.d.create, webBase: this.d.webBase, ownNumber: m.number, now };
      const r = createPrompt(draft.description ? 'c_cat' : 'c_desc', draft, deps);
      const detail = [draft.description, draft.amount ? naira(draft.amount) : undefined,
        draft.phone ? `Buyer: ${maskedPhone(draft.phone)}` : undefined].filter(Boolean).join(' · ');
      out.push({ text: `*New seller deal draft*\n${detail || 'Let’s fill in the details.'}\nNothing has been created or paid. Check the draft and confirm the final review before sending. Delivery cost, if separate, must be agreed in Cleer.` });
      out.push(...r.replies.map(x => x.interactive ? { text: menuText(x.interactive), interactive: x.interactive } : x));
      const last = r.replies.at(-1)?.interactive;
      return { out, session: r.next ? { step: r.next.step, draft: r.next.draft, options: last ? optionIds(last) : undefined } : null, handoff };
    }

    // The seller's bank account, in chat: "BANK", or an answer inside it. Any menu choice leaves it.
    const banking = !!session?.step?.startsWith('b_') && (!choice || choice.startsWith('wa_b_'));
    if (this.d.bank && (banking || choice === 'wa_bank' || (!choice && idle && /^(bank|add (my )?bank|my bank|change (my )?bank)[.! ]*$/i.test(text.trim())))) {
      const r = banking ? await bankStep(session!.step, session!.draft ?? {}, text, choice, userId, this.d.bank, m.number) : bankStart();
      out.push(...r.replies.map(x => x.interactive ? { text: menuText(x.interactive), interactive: x.interactive } : x));
      const last = r.replies.at(-1)?.interactive;
      if (r.saved && this.d.create) { const ask = saleStart(); out.push(...ask.replies); return { out, session: { step: ask.next!.step, draft: ask.next!.draft }, handoff }; }
      if (r.saved) { const menu = this.menu(''); out.push({ text: menuText(menu), interactive: menu }); return { out, session: { step: 'menu', options: optionIds(menu) }, handoff }; }
      return { out, session: r.next ? { step: r.next.step, draft: r.next.draft, options: last ? optionIds(last) : undefined } : null, handoff };
    }

    // A sale in one message (sale-flow.ts): "SELL", or an answer inside it. Any menu choice leaves it.
    const selling = !!session?.step?.startsWith('q_') && (!choice || choice.startsWith('wa_q_'));
    if (this.d.create && (selling || choice === 'wa_sell' || (!choice && idle && /^(sell|sell something|sell again|new sale)[.! ]*$/i.test(text.trim())))) {
      const deps: CreateDeps = { ...this.d.create, webBase: this.d.webBase, ownNumber: m.number, now: this.d.now ?? Date.now };
      const r = selling ? await saleStep(session!.step, session!.draft ?? {}, text, choice, userId, deps) : saleStart();
      if (r.needsBank && this.d.bank) {
        const ask = bankStart('*First, where should I pay you?*');
        return { out: ask.replies, session: { step: ask.next!.step, draft: ask.next!.draft }, handoff };
      }
      if (r.needsBank) return { out: [{ text: `*Add your bank account first*\nSave it in Cleer, then send *SELL* again:\n${this.link('/profile')}` }], session: null, handoff };
      out.push(...r.replies.map(x => x.interactive ? { text: menuText(x.interactive), interactive: x.interactive } : x));
      const last = r.replies.at(-1)?.interactive;
      return { out, session: r.next ? { step: r.next.step, draft: r.next.draft, options: last ? optionIds(last) : undefined } : null, handoff };
    }

    // Inside "Start a deal": answers and its own options go to the create flow; any other menu choice leaves it.
    const creating = session?.step?.startsWith('c_') && (!choice || choice.startsWith('wa_c_'));
    if ((creating || choice === 'wa_start') && this.d.create) {
      const deps: CreateDeps = { ...this.d.create, webBase: this.d.webBase, ownNumber: m.number, now: this.d.now ?? Date.now };
      // The nonce is included in the final review button. A stale button cannot confirm a different draft.
      // A distinct, atomic claim prevents duplicate confirmations, even with two different inbound message IDs.
      if (creating && session?.step === 'c_confirm' && session.draft?.textDraftId &&
          choice === `wa_c_create:${session.draft.textDraftId}`) {
        if (!(await this.d.store.claim(`seller-draft:${userId}:${session.draft.textDraftId}`))) return {
          out: [{ text: 'This confirmation was already received. Check My deals before starting again.' }], session: null, handoff: false };
      }
      const r = creating ? await createStep({ step: session!.step, draft: session!.draft ?? {} } as Step, text, choice, userId, deps) : startCreate();
      out.push(...r.replies.map(x => x.interactive ? { text: menuText(x.interactive), interactive: x.interactive } : x));
      const last = r.replies.at(-1)?.interactive;
      next = r.next ? { step: r.next.step, draft: r.next.draft, options: last ? optionIds(last) : undefined } : null;
      if (r.created) { next = null; this.addLine(out, await this.invited(userId, r.created, session?.draft?.description ?? '')); }
      return { out, session: next as WaSession | null, handoff };
    }

    // Typed "change my address" / "new address": the buyer's deals where that's possible now.
    if (!choice && this.d.newAddress && /^(change|new|update)\s+(my\s+)?(delivery\s+)?address[.! ]*$/i.test(text.trim())) {
      const ok: Row[] = [];
      for (const a of (await this.d.deals(userId)).filter(a => roleOf(a, userId) === 'buyer' && ['FUNDED', 'IN_PROGRESS'].includes(a.status)).slice(0, 5))
        if (await this.d.newAddress.can(userId, a.id).catch(() => false)) ok.push(a);
      if (ok.length === 1) { const r = askNewAddress(ok[0].id, String(ok[0].shortCode)); return { out: r.out, session: r.session as WaSession, handoff }; }
      if (!ok.length) { out.push({ text: 'None of your orders can change address right now. You can change it once after paying, and once more when the rider has it. Otherwise call your rider or message the seller.' }); return { out, session: null, handoff }; }
      show({ kind: 'list', body: '*Which delivery?*', button: 'Choose', footer: FOOTER, sections: [{ title: 'Change address', options: ok.map(a => ({ id: `wa_na:${a.id}`, ...dealLine(a, userId) })) }] });
      return { out, session: next, handoff };
    }

    // Find a product: the menu option, a typed request ("find iPhone 13 in Ikeja"), or an answer to its questions.
    const asked = !choice ? findRequest(text) : null;
    const inFind = !choice && (session?.step === 'f_item' || session?.step === 'f_area');
    if (this.d.find && (choice === 'wa_find' || asked !== null || inFind)) {
      // A whole new request typed while being asked for the area starts again from that request.
      const fresh = choice === 'wa_find' || asked !== null;
      const searching = !!asked || inFind;
      if (searching && !(await this.d.limit('waFind', m.number, WA_FIND.perHour, 3600))) {
        out.push({ text: 'You’ve searched a lot in the last hour. Please try again a little later, or reply *MENU*.' });
        return { out, session: null, handoff };
      }
      const r = await findTurn(userId, choice === 'wa_find' ? '' : asked ?? text, fresh ? null : session, this.d.find, p => this.link(p));
      return { out: r.out, session: r.session, handoff };
    }

    const [kind, arg, id] = (choice ?? '').split(':');
    switch (kind) {
      case 'wa_menu': show(this.menu(greeting && this.d.firstName ? await this.d.firstName(userId).catch(() => '') : '')); break;
      case 'wa_more': show(this.more()); break;
      case 'wa_business': if (this.d.commerce) { const r = await this.d.commerce({ kind: 'help' },userId); out.push({ text: r.text }); break; } show(this.menu('')); break;
      case 'wa_start':
        out.push({ text: `*Start a new deal*\nChoose buying or selling, the amount and the other person in Cleer:\n${this.link('/agreements/create_agreement/send')}` });
        break;
      case 'wa_deals': case 'wa_pick': {
        const want: Record<string, (a: Row) => boolean> = {
          pay: a => a.status === 'AWAITING_FUNDING' && roleOf(a, userId) === 'buyer',
          release: a => a.status === 'READY_FOR_RELEASE' && roleOf(a, userId) === 'buyer',
          problem: a => ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(a.status),
          receipt: a => RECEIPT_STATUSES.has(a.status),
          askcancel: a => nextActions(a, roleOf(a, userId)!).includes('askcancel'),
          cantsend: a => nextActions(a, roleOf(a, userId)!).includes('cantsend'),
        };
        const all = await this.d.deals(userId);
        const list = kind === 'wa_pick' && want[arg] ? all.filter(want[arg]) : all;
        if (!list.length) {
          out.push({ text: kind === 'wa_pick' ? '*You’re all caught up*\nNo deals need this right now.' : '*No deals yet*\nTap *Start a deal* to set up your first one. It takes about two minutes.' });
          show(this.menu(''));
          break;
        }
        const options: WhatsAppOption[] = list.slice(0, 10).map(a => ({ id: kind === 'wa_pick' ? `wa_act:${arg}:${a.id}` : `wa_deal:${a.id}`, ...dealLine(a, userId) }));
        show({ kind: 'list', body: kind === 'wa_pick' ? '*Which deal?*' : `*Your deals* (${list.length > 10 ? 'latest 10' : list.length})\nTap a deal to see its details and next step.`, button: 'View deals', footer: FOOTER,
          sections: [{ title: 'Your deals', options }] }, { dealIds: list.slice(0, 10).map(a => a.id) });
        break;
      }
      case 'wa_deal': {
        const deal = await this.ownDeal(arg, userId);
        if (!deal) { out.push({ text: 'We couldn’t find that deal on your account.' }); show(this.menu('')); break; }
        const role = roleOf(deal, userId)!;
        const actions = nextActions(deal, role);
        const canMove = role === 'buyer' && !!this.d.newAddress && ['FUNDED', 'IN_PROGRESS'].includes(deal.status) && await this.d.newAddress.can(userId, deal.id).catch(() => false);
        const options: WhatsAppOption[] = [...actions.map(a => ({ id: `wa_act:${a}:${deal.id}`, title: ACTION_TITLES[a] })), ...(canMove ? [{ id: `wa_na:${deal.id}`, title: NA_TITLE }] : []), { id: 'wa_menu', title: 'Main menu' }];
        const body = `${dealSummary(deal, userId)}${actions.length ? '\n\n*Next step:* choose below.' : '\n\nNothing to do on this deal right now.'}`;
        show(options.length <= 3 ? { kind: 'buttons', header: `Deal ${deal.shortCode}`, body, footer: FOOTER, options }
          : { kind: 'list', body, button: 'Options', footer: FOOTER, sections: [{ title: deal.shortCode, options }] }, { dealId: deal.id });
        break;
      }
      case 'wa_act': {
        const deal = await this.ownDeal(id, userId);
        const action = arg as DealAction;
        // A receipt is offered (More → Receipts) for every paid deal, not only where the deal card shows the button.
        const allowed = deal && (nextActions(deal, roleOf(deal, userId)!).includes(action) || (action === 'receipt' && RECEIPT_STATUSES.has(deal.status)));
        if (!deal || !allowed) {
          out.push({ text: deal ? `That isn’t available any more. The deal is now: ${STATUS_WORDS[deal.status] ?? deal.status}.` : 'I couldn’t find that deal on your account.' });
          show(this.menu('')); break;
        }
        const page = `/agreements/details/${deal.id}`;
        if (action === 'pay') {
          const delivery = deliveryPaymentBlock(deal);
          if (delivery) {
            const next = delivery === 'DELIVERY_ADDRESS_NEEDED'
              ? 'Add the delivery address first.'
              : 'The seller still needs to choose delivery.';
            out.push({ text: `${next} You’ll see the full price before paying: ${this.link(page)}` });
            break;
          }
          // The total the checkout will collect (amount plus the buyer's share of the fee), so the chat and the payment page agree.
          // WA-Chat-Pay: the card, then "Pay securely:" and the link for the total the checkout collects.
          const total = collectTotal({ amount: Number(deal.amount), feeBearer: deal.feeBearer });
          out.push({ image: { stage: 'pay', amount: deal.amount }, text: [`*Pay safely through ${WA.brand}*`,
            `Pay for deal *${deal.shortCode}*`,
            `Your payment is held safely, not sent to the seller, until you confirm delivery. Pay by card, bank transfer or USSD.`, '',
            '*Pay securely:*', `Pay ${naira(total)} on ${WA.brand}: ${this.link(`${page}?action=pay`)}`].join('\n') });
        }
        else if (action === 'release' && this.d.pinPage && this.d.store.newPinToken) {
          const token = await this.d.store.newPinToken(m.number, userId, 'release', deal.id);
          out.push({ image: { stage: 'release', amount: deal.amount }, text: [`*Confirm delivery · ${deal.shortCode}*`,
            `If everything arrived as agreed, release *${naira(deal.amount)}* to the seller. You’ll confirm with your Cleer PIN on a secure Cleer page.`, '',
            '*Confirm and release:*', this.link(`/w/pin/${token}`), '',
            '_Link works once, for 10 minutes. Never share it._', 'Something wrong? Don’t release. Reply *PROBLEM* instead.'].join('\n') });
        }
        else if (action === 'release') out.push({ image: { stage: 'release', amount: deal.amount }, text: `*Confirm delivery · ${deal.shortCode}*\nIf everything arrived as agreed, release the payment to the seller. You’ll confirm with your Cleer PIN.\n\n*Confirm and release:*\n${this.link(`${page}?action=release`)}\n\nSomething wrong? Don’t release. Reply *PROBLEM* instead.` });
        else if (action === 'track') out.push({ text: `*Delivery · ${deal.shortCode}*\nStatus: ${STATUS_WORDS[deal.status] ?? deal.status}\n\n*Live tracking:*\n${this.link(`${page}?tab=delivery`)}` });
        else if (action === 'receipt') out.push({ text: `*Receipt · ${deal.shortCode}*\n${this.link(`${page}?action=receipt`)}` });
        else if (action === 'problem' || action === 'agent') { handoff = true; out.push(await this.problem(userId, deal)); } else if (action === 'decline') {
          show({ kind: 'buttons', header: `Deal ${deal.shortCode}`, body: '*Decline this deal?*\nThis can’t be undone.', options: [{ id: `wa_do:decline:${deal.id}`, title: 'Yes, decline' }, { id: `wa_deal:${deal.id}`, title: 'No, go back' }] });
        } else if (action === 'cantsend' || action === 'askcancel') {
          // After payment nobody cancels alone: one side asks, the other agrees (or Cleer decides after 24 hours).
          // A seller who has not sent anything cancels alone (CEO, 20 Dec 2026); a buyer asks and the seller answers.
          const body = action === 'cantsend'
            ? '*Can’t send this?*\nThe sale ends now and the buyer’s payment is refunded. This can’t be undone.'
            : '*Cancel this order?*\nIt has not been sent yet. If the seller agrees, you get your money back. The Cleer fee is not refunded, because you chose to cancel.';
          show({ kind: 'buttons', header: `Deal ${deal.shortCode}`, body, options: [{ id: `wa_do:${action}:${deal.id}`, title: action === 'cantsend' ? 'Yes, cancel the sale' : 'Yes, ask to cancel' }, { id: `wa_deal:${deal.id}`, title: 'No, go back' }] });
        } else if (action === 'agreecancel') {
          show({ kind: 'buttons', header: `Deal ${deal.shortCode}`, body: '*Agree to cancel?*\nThe deal ends and any refund goes back to the account that paid. This can’t be undone.',
            options: [{ id: `wa_do:agreecancel:${deal.id}`, title: 'Yes, cancel the deal' }, { id: `wa_deal:${deal.id}`, title: 'No, go back' }] });
        } else if (action === 'refusecancel') {
          out.push(...await this.run(userId, 'refusecancel', deal));
        } else out.push(...await this.run(userId, action as 'accept' | 'remind', deal));
        // Remember which deal this was about, so a typed PROBLEM after it (as the release message invites) reaches it.
        if (!next) next = { step: 'menu', options: session?.options, dealId: deal.id };
        break;
      }
      case 'wa_na': {
        const deal = await this.ownDeal(arg, userId);
        if (!deal || roleOf(deal, userId) !== 'buyer' || !this.d.newAddress || !(await this.d.newAddress.can(userId, deal.id).catch(() => false))) {
          out.push({ text: 'The address can’t be changed on that delivery right now. Call your rider.' }); show(this.menu('')); break;
        }
        const r = askNewAddress(deal.id, String(deal.shortCode));
        out.push(...r.out); next = r.session as WaSession;
        break;
      }
      case 'wa_do': {
        const deal = await this.ownDeal(id, userId);
        if (deal && arg === 'decline' && nextActions(deal, roleOf(deal, userId)!).includes('decline')) out.push(...await this.run(userId, 'decline', deal));
        else if (deal && (arg === 'cantsend' || arg === 'askcancel') && nextActions(deal, roleOf(deal, userId)!).includes(arg)) out.push(...await this.run(userId, arg, deal));
        else if (deal && arg === 'agreecancel' && nextActions(deal, roleOf(deal, userId)!).includes('agreecancel')) out.push(...await this.run(userId, 'agreecancel', deal));
        else { out.push({ text: 'That isn’t available any more.' }); show(this.menu('')); }
        break;
      }
      // "Disconnect" picked by typing its number (a tap is handled before this, with STOP).
      case 'wa_unlink_yes':
        await this.d.store.unlinkNumber(m.number);
        out.push({ text: DISCONNECTED });
        break;
      case 'wa_unlink':
        show({ kind: 'buttons', header: HEADER, body: '*Disconnect WhatsApp?*\nYou’ll stop getting deal updates on this number.', options: [{ id: 'wa_unlink_yes', title: 'Disconnect' }, { id: 'wa_menu', title: 'Keep connected' }] });
        break;
      default:
        if (/^problem\b/i.test(text)) {
          handoff = true;
          // PROBLEM typed after a message about a deal (its details, the release link) is about that deal.
          const deal = await this.ownDeal(session?.dealId, userId);
          out.push(deal ? await this.problem(userId, deal) : { text: '*We’re on it*\nA Cleer team member will reply here. Please tell us the deal code and what happened.' });
          break;
        }
        out.push({ text: `Sorry, we didn’t understand that. Choose an option below${this.d.tools ? ', reply *ALL* to see everything you can do here,' : ','} or reply *AGENT* to chat with the Cleer team.${this.d.sellerText ? '\n\nSelling? Try: I sold shoes for 35k to 0803…' : ''}${this.d.find ? `\n\n${FIND_HINT}` : ''}` });
        show(this.menu(''));
    }
    return { out, session: next as WaSession | null, handoff };
  }

  /** Report a problem on a deal: staff are asked to reply, and a paid deal's automatic release is paused meanwhile. */
  private async problem(userId: string, deal: Row): Promise<Outgoing> {
    const paid = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(deal.status);
    let paused = false;
    if (paid && this.d.hold) {
      // If the pause can't be placed, staff still get the chat; the message just doesn't promise a pause.
      try { await this.d.hold(userId, deal); paused = true; } catch { paused = false; }
    }
    // Prototype v2 ("Buyer · report a problem"): say sorry, say the money is locked, ask what is wrong and for photos.
    return { text: ['*Sorry about that. We’re on it.*', `A person at Cleer will review *${deal.shortCode}* and reply here.`,
      'Tell us what is wrong (damaged, wrong item, not as described) and send 2 or 3 photos or a short video.', '',
      paused ? 'We’ve paused the payment while we look into it, so the seller cannot receive it. Until it’s sorted, don’t release the payment.' : 'Until it’s sorted, don’t release the payment.'].join('\n') };
  }

  /** What this chat can do here, for the ALL index. */
  private features(): Features {
    return { sell: !!this.d.create, bank: !!this.d.bank, find: !!this.d.find, commerce: !!this.d.commerce, pay: !!this.d.pay, rider: !!this.d.rider,
      photo: !!this.d.photo, offers: !!this.d.orders, tools: this.d.tools ?? {} };
  }

  private async ownDeal(id: string | undefined, userId: string) {
    if (!id || !/^[A-Za-z0-9-]{8,64}$/.test(id)) return null;
    const deal = await this.d.deal(id);
    return deal && roleOf(deal, userId) ? deal : null;
  }

  private async run(userId: string, action: 'accept' | 'decline' | 'remind' | 'askcancel' | 'agreecancel' | 'refusecancel' | 'cantsend', deal: Row): Promise<Outgoing[]> {
    try {
      return [{ text: await this.d.act(userId, action, deal) }];
    } catch (e: any) {
      const [, message] = String(e?.message ?? '').split('|');
      return [{ text: `${message && message.length < 200 ? message : 'That didn’t work.'}\n\n*Finish it in Cleer:*\n${this.link(`/agreements/details/${deal.id}`)}` }];
    }
  }
}
