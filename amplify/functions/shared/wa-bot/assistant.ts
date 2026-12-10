import { createHash } from 'node:crypto';
import type { WhatsAppImage, WhatsAppInteractive, WhatsAppOption } from '../termii-whatsapp';
import { ACTION_TITLES, dealLine, dealSummary, naira, nextActions, RECEIPT_STATUSES, roleOf, STATUS_WORDS, type DealAction } from './deals';
import type { WaSession, WaStore } from './store';
import { createStep, startCreate, type CreateDeps, type Step } from './create-flow';
import { signupStep, signupWelcome, type SignupDeps } from './signup-flow';
import { normalizePayCode, validPayCode } from '../pay-code-guard';
import { currentJob, isRiderTurn, riderChat, type RiderChatDeps } from './rider-chat';
import { collectTotal, feeShares } from '../level-perks';

type Row = Record<string, any>;
/** `image` is a branded card from WHATSAPP_MEDIA_BASE, sent with the text as its caption. */
export type Outgoing = { text: string; interactive?: WhatsAppInteractive; image?: string };
export type Incoming = { messageId: string; threadId: string; number: string; name: string; text: string; choiceId?: string };

export interface AssistantDeps {
  store: Pick<WaStore, 'claim' | 'link' | 'linkNumber' | 'newLinkToken' | 'unlinkNumber' | 'session' | 'saveSession' | 'clearSession'> & Partial<Pick<WaStore, 'newPinToken'>>;
  threads: {
    thread(id: string): Promise<Row | undefined>;
    reply(input: { threadId: string; requestId: string; text: string; actor: string; name: string; resolve: boolean; interactive?: WhatsAppInteractive | WhatsAppImage }): Promise<unknown>;
    setAssistantState(threadId: string, status: 'AI' | 'WAITING_HUMAN', userId?: string, force?: boolean): Promise<void>;
  };
  deals(userId: string): Promise<Row[]>;
  deal(id: string): Promise<Row | null>;
  /** Existing Cleer actions, run as the linked customer. They throw "CODE|message" on refusal, as in the app. */
  act(userId: string, action: 'accept' | 'decline' | 'remind', deal: Row): Promise<string>;
  limit(name: string, subject: string, max: number, windowSec: number): Promise<boolean>;
  webBase: string;
  /** Starting deals in chat. Without it, "Start a deal" sends a link to the app instead. */
  create?: Pick<CreateDeps, 'payouts' | 'banks' | 'lookup' | 'create'>;
  /** The customer's first name on Cleer (their WhatsApp profile name can be anything). */
  firstName?(userId: string): Promise<string>;
  /** Creating a Cleer account in chat (WHATSAPP_SIGNUP_ENABLED). Without it, new numbers get the connect link. */
  signup?: Omit<SignupDeps, 'webBase' | 'phone'>;
  /** Money steps use the secure PIN page (/w/pin/:token) instead of signing in to the app (WHATSAPP_PIN_PAGE_ENABLED). */
  pinPage?: boolean;
  /** Where the branded cards are served (https://…/wa). Empty: plain text only. */
  mediaBase?: string;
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
  now?: () => number;
}

export const ASSISTANT_ACTOR = 'system:whatsapp-assistant';
const MENU_WORDS = /^(menu|hi|hello|hey|start|home|send funds|good (morning|afternoon|evening))[.! ]*$/i;
const LEAVE_STAFF_WORDS = /^menu[.! ]*$/i;
/** How long a chat handed to staff stays quiet if no team member picks it up. */
const STAFF_WAIT_MS = 2 * 60 * 60 * 1000;
const AGENT_WORDS = /^(agent|human|person|talk to (a )?(person|human|agent)|help me)[.! ]*$/i;
const STOP_WORDS = /^(stop|unlink|disconnect|unsubscribe)[.! ]*$/i;
const CODE = /\b([A-Z0-9]{4}-[A-Z0-9]{4}(?:-[A-Z0-9]{4})?)\b/i;
const DISCONNECTED = '*WhatsApp disconnected*\nThis number is no longer connected to your Cleer account, and we won’t send updates here.\n\nSend *hi* any time to connect again.';

/** Plain-text form of a menu: used as the inbox record and for anyone who types a number instead of tapping. */
export function menuText(m: WhatsAppInteractive) {
  const options = m.kind === 'buttons' ? m.options : m.sections.flatMap(s => s.options);
  return [m.body, ...options.map((o, i) => `${i + 1}. ${o.title}${o.description ? ` (${o.description})` : ''}`)].join('\n');
}
const optionIds = (m: WhatsAppInteractive) => (m.kind === 'buttons' ? m.options : m.sections.flatMap(s => s.options)).map(o => o.id);
/** Every button message carries the Cleer header and this footer, so the chat reads like one product. */
export const HEADER = 'Cleer';
export const FOOTER = 'Cleer · Payment held safely until delivery';
const firstName = (name: string) => (name.trim().split(/\s+/)[0] ?? '').replace(/[^\p{L}'-]/gu, '').slice(0, 30);

export class WhatsAppAssistant {
  constructor(private d: AssistantDeps) {}

  private link(path: string) { return new URL(path, this.d.webBase).href; }
  /** A branded card for this message, or nothing when cards are off. */
  private rich(o: Outgoing) {
    if (o.interactive) return o.interactive;
    const card = this.card(o);
    return card && o.text.length <= 1024 ? card : undefined;
  }
  private card(o: Outgoing) {
    const base = this.d.mediaBase?.replace(/\/+$/, '');
    return o.image && base && /^https:\/\//.test(base) ? { kind: 'image' as const, url: `${base}/${o.image}` } : undefined;
  }
  /**
   * A message with option buttons can't carry a picture through Termii, so its Cleer card goes just before it, captioned
   * with the message's title line. Without this the card was silently dropped from every message that has buttons.
   */
  private expand(out: Outgoing[]): Outgoing[] {
    return out.flatMap(o => {
      const card = o.interactive ? this.card(o) : undefined;
      return card ? [{ text: o.text.split('\n')[0].slice(0, 200), image: o.image }, { ...o, image: undefined }] : [o];
    });
  }

  async handle(m: Incoming): Promise<'duplicate' | 'limited' | 'staff' | 'handled'> {
    if (!(await this.d.store.claim(m.messageId))) return 'duplicate';
    if (!(await this.d.limit('waBot', m.number, 30, 600))) { await this.passToStaff(m); return 'limited'; }
    const text = m.text.trim();
    const thread = await this.d.threads.thread(m.threadId);
    // Staff are handling this chat: stay quiet unless the customer taps a Cleer option or asks for the menu by name.
    // A greeting is part of the conversation with staff, not a request to leave it. A hand-off no team member picked up
    // within STAFF_WAIT_MS stops silencing the chat, so a customer is never left with no answer at all.
    const waited = (this.d.now ?? Date.now)() - Date.parse(thread?.assistantHandoffAt ?? '');
    const withStaff = thread?.status === 'HUMAN' || (thread?.status === 'WAITING_HUMAN' && !!thread.assistantHandoffAt && !(waited >= STAFF_WAIT_MS));
    // STOP always works, even mid-conversation with staff: a customer must always be able to switch updates off.
    const explicit = !!m.choiceId || STOP_WORDS.test(text) || (withStaff ? LEAVE_STAFF_WORDS : MENU_WORDS).test(text);
    if (withStaff && !explicit) return 'staff';

    const link = await this.d.store.link(m.number);
    const out: Outgoing[] = [];
    let session: WaSession | null = await this.d.store.session(m.number);
    let handoff = false;
    let linkedNow: string | undefined;

    const payCode = !m.choiceId && this.d.payCode && !session ? normalizePayCode(text) : '';
    if (payCode && validPayCode(payCode) && text.trim().length <= 12) {
      out.push({ text: await this.payCodeReply(m.number, payCode) });
    } else if (STOP_WORDS.test(text) || m.choiceId === 'wa_unlink_yes') {
      if (link) await this.d.store.unlinkNumber(m.number);
      out.push({ text: link ? DISCONNECTED : 'This WhatsApp number isn’t connected to a Cleer account. Send *hi* to connect it.' });
    } else if (AGENT_WORDS.test(text) || m.choiceId === 'wa_agent') {
      handoff = true;
      out.push({ text: '*A Cleer team member will reply here*\nTell us what you need help with, and include the deal code if you have one.' });
    } else if (this.d.rider && await this.riderTurn(m.number, text, m.choiceId, session, !!link)) {
      const r = await riderChat(m.number, text, m.choiceId, session, this.d.rider);
      out.push(...r.out); session = r.session; handoff = r.handoff;
    } else if (!link && this.d.signup) {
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
    for (const [i, o] of this.expand(out).entries()) {
      await this.d.threads.reply({ threadId: m.threadId, requestId: createHash('sha256').update(`bot:${m.messageId}:${i}`).digest('hex').slice(0, 32),
        text: o.interactive ? menuText(o.interactive) : o.text, interactive: this.rich(o), actor: ASSISTANT_ACTOR, name: 'Cleer assistant', resolve: false });
    }
    await this.d.threads.setAssistantState(m.threadId, handoff ? 'WAITING_HUMAN' : 'AI', link?.userId ?? linkedNow, explicit || !!linkedNow);
    return 'handled';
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

  /** After the PIN page released a payment: say so in the chat and show the menu again. */
  async released(threadId: string, number: string, deal: Row) {
    const thread = await this.d.threads.thread(threadId);
    if (!thread || thread.channelAddress !== number) return 'no-thread';
    const menu: WhatsAppInteractive = { ...this.menu(''), body: [`✅ *Payment released · ${deal.shortCode}*`,
      `You confirmed delivery, so Cleer is now paying the seller ${naira(deal.amount)}. Thanks for using Cleer.`, '', 'What would you like to do next?'].join('\n') };
    await this.d.store.saveSession(number, { step: 'menu', options: optionIds(menu) });
    await this.d.threads.reply({ threadId, requestId: createHash('sha256').update(`released:${deal.id}`).digest('hex').slice(0, 32),
      text: menuText(menu), interactive: menu, actor: ASSISTANT_ACTOR, name: 'Cleer assistant', resolve: false });
    return 'sent';
  }

  /** A number with no Cleer account: create one in chat, or connect an existing account. */
  /** The same page the code opens in the app, from Cleer's own site, with the usual warning. 20 lookups an hour. */
  private async payCodeReply(number: string, code: string): Promise<string> {
    if (!(await this.d.limit('waPayCode', number, 20, 3600))) return 'Too many codes for now. Try again in an hour, or open the Cleer app and tap *Pay a code*.';
    let found: { title: string; seller: string; url: string } | null = null;
    try { found = await this.d.payCode!(code); } catch { found = null; }
    if (!found || !found.url.startsWith(`${this.d.webBase}/`)) return `We couldn’t find an open pay code *${code}*. Check it against the video or picture, and only ever pay on ${this.d.webBase.replace(/^https:\/\//, '')}.`;
    return `*${found.title}* from *${found.seller}*\nPay safely here: ${found.url}\n\nYour money is held by Cleer until you confirm you got it. Cleer never asks for your PIN or a code in chat.`;
  }

  private async signup(m: Incoming, text: string, session: WaSession | null): Promise<{ out: Outgoing[]; session: WaSession | null; userId?: string }> {
    const choice = m.choiceId;
    const inFlow = session?.step?.startsWith('s_') && (!choice || choice.startsWith('wa_s_')) && !(MENU_WORDS.test(text) && !choice);
    const deps: SignupDeps = { ...this.d.signup!, webBase: this.d.webBase, phone: m.number };
    let r;
    try {
      r = inFlow ? await signupStep(session!.step, session!.draft ?? {}, text, choice, deps)
        : choice?.startsWith('wa_s_') ? await signupStep('s_intro', {}, text, choice, deps) : signupWelcome();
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
      const hello = this.d.firstName ? firstName(await this.d.firstName(r.userId).catch(() => '')) : '';
      const menu: WhatsAppInteractive = { ...this.menu(''), body: [`✅ *Your Cleer account is ready${hello ? `, ${hello}` : ''}*`,
        'This WhatsApp number is now connected to it.', '', 'What would you like to do?', '',
        '🔒 _The first time you pay or release money, we’ll ask you to set a Cleer PIN on a secure page. We never ask for it in chat._'].join('\n') };
      out.push({ text: menuText(menu), interactive: menu });
      return { out, session: { step: 'menu', options: optionIds(menu) }, userId: r.userId };
    }
    const last = r.replies.at(-1)?.interactive;
    return { out, session: r.next ? { step: r.next.step, draft: r.next.draft, options: last ? optionIds(last) : undefined } : null };
  }

  private async connectMessage(m: Incoming): Promise<Outgoing> {
    if (!(await this.d.limit('waLinkToken', m.number, 3, 3600))) {
      return { text: 'We’ve already sent you a connect link. Please use the latest one, or try again in an hour.\n\nReply *AGENT* to chat with the Cleer team.' };
    }
    const token = await this.d.store.newLinkToken(m.number);
    return { image: 'wa-welcome.png', text: ['*Welcome to Cleer*',
      'Buy and sell with anyone, safely. Cleer holds the payment until the buyer confirms delivery.', '',
      'Connect your Cleer account to check your deals, start new ones and get updates right here.', '',
      '*Connect your account:*', this.link(`/w/${token}`), '',
      'New to Cleer? The same link lets you sign up.', '_Link valid for 15 minutes · Reply AGENT for help_'].join('\n') };
  }

  private menu(name: string): WhatsAppInteractive {
    const hello = firstName(name);
    return { kind: 'buttons', header: HEADER, body: `${hello ? `Hi ${hello}, w` : 'W'}hat would you like to do?`, footer: FOOTER,
      options: [{ id: 'wa_deals', title: 'My deals' }, { id: 'wa_start', title: 'Start a deal' }, { id: 'wa_more', title: 'More' }] };
  }
  private more(): WhatsAppInteractive {
    return { kind: 'list', body: '*More options*\nChoose what you need.', button: 'See options', footer: FOOTER, sections: [{ title: 'Cleer', options: [
      { id: 'wa_pick:pay', title: 'Pay for a deal', description: 'Pay safely into Cleer' }, { id: 'wa_pick:release', title: 'Confirm delivery', description: 'Release the payment to the seller' },
      { id: 'wa_pick:problem', title: 'Report a problem', description: 'We pause the payment and help' }, { id: 'wa_pick:receipt', title: 'Receipts', description: 'Get a receipt for a deal' },
      { id: 'wa_agent', title: 'Talk to the Cleer team', description: 'A person replies here' }, { id: 'wa_unlink', title: 'Disconnect WhatsApp', description: 'Stop using Cleer on this number' } ] }] };
  }

  private async linked(m: Incoming, userId: string, text: string, session: WaSession | null) {
    const out: Outgoing[] = [];
    let next: WaSession | null = null, handoff = false;
    const show = (i: WhatsAppInteractive, extra: Partial<WaSession> = {}) => { out.push({ text: menuText(i), interactive: i }); next = { step: 'menu', options: optionIds(i), ...extra }; };
    // A typed number picks from the last menu, for anyone who can't or doesn't tap.
    let choice = m.choiceId;
    if (!choice && /^\d{1,2}$/.test(text) && session?.options?.[Number(text) - 1]) choice = session.options[Number(text) - 1];
    const typedCode = !choice ? CODE.exec(text)?.[1]?.toUpperCase() : undefined;

    if (!choice && typedCode) {
      const deal = (await this.d.deals(userId)).find(a => a.shortCode === typedCode);
      if (deal) choice = `wa_deal:${deal.id}`;
    }
    const greeting = !choice && MENU_WORDS.test(text);
    if (greeting) choice = 'wa_menu';

    // Inside "Start a deal": answers and its own options go to the create flow; any other menu choice leaves it.
    const creating = session?.step?.startsWith('c_') && (!choice || choice.startsWith('wa_c_'));
    if ((creating || choice === 'wa_start') && this.d.create) {
      const deps: CreateDeps = { ...this.d.create, webBase: this.d.webBase, ownNumber: m.number, now: this.d.now ?? Date.now };
      const r = creating ? await createStep({ step: session!.step, draft: session!.draft ?? {} } as Step, text, choice, userId, deps) : startCreate();
      out.push(...r.replies.map(x => x.interactive ? { text: menuText(x.interactive), interactive: x.interactive } : x));
      const last = r.replies.at(-1)?.interactive;
      next = r.next ? { step: r.next.step, draft: r.next.draft, options: last ? optionIds(last) : undefined } : null;
      if (r.created) next = null;
      return { out, session: next as WaSession | null, handoff };
    }

    const [kind, arg, id] = (choice ?? '').split(':');
    switch (kind) {
      case 'wa_menu': show(this.menu(greeting && this.d.firstName ? await this.d.firstName(userId).catch(() => '') : '')); break;
      case 'wa_more': show(this.more()); break;
      case 'wa_start':
        out.push({ text: `*Start a new deal*\nChoose buying or selling, the amount and the other person in Cleer:\n${this.link('/agreements/create_agreement/send')}` });
        break;
      case 'wa_deals': case 'wa_pick': {
        const want: Record<string, (a: Row) => boolean> = {
          pay: a => a.status === 'AWAITING_FUNDING' && roleOf(a, userId) === 'buyer',
          release: a => a.status === 'READY_FOR_RELEASE' && roleOf(a, userId) === 'buyer',
          problem: a => ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(a.status),
          receipt: a => RECEIPT_STATUSES.has(a.status),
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
        const options: WhatsAppOption[] = [...actions.map(a => ({ id: `wa_act:${a}:${deal.id}`, title: ACTION_TITLES[a] })), { id: 'wa_menu', title: 'Main menu' }];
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
          // The total the checkout will collect (amount plus the buyer's share of the fee), so the chat and the payment page agree.
          const total = collectTotal({ amount: Number(deal.amount), feeBearer: deal.feeBearer });
          const fee = feeShares(Number(deal.amount), deal.feeBearer).buyer;
          out.push({ image: 'wa-pay.png', text: ['*Pay safely into Cleer*',
            `Pay for deal *${deal.shortCode}*: *${naira(total)}*${fee > 0 ? ` (${naira(deal.amount)} + ${naira(fee)} Cleer fee)` : ''}.`,
            'Your payment is held safely, not sent to the seller, until you confirm delivery. Pay by card, bank transfer or USSD.', '',
            `*Pay ${naira(total)} on Cleer:*`, this.link(`${page}?action=pay`), '',
            '🔒 _We never ask for your PIN or card details in chat._'].join('\n') });
        }
        else if (action === 'release' && this.d.pinPage && this.d.store.newPinToken) {
          const token = await this.d.store.newPinToken(m.number, userId, 'release', deal.id);
          out.push({ image: 'wa-release.png', text: [`*Confirm delivery · ${deal.shortCode}*`,
            `If everything arrived as agreed, release *${naira(deal.amount)}* to the seller. You’ll confirm with your Cleer PIN on a secure Cleer page.`, '',
            '*Confirm and release:*', this.link(`/w/pin/${token}`), '',
            '_Link works once, for 10 minutes. Never share it._', 'Something wrong? Don’t release. Reply *PROBLEM* instead.'].join('\n') });
        }
        else if (action === 'release') out.push({ image: 'wa-release.png', text: `*Confirm delivery · ${deal.shortCode}*\nIf everything arrived as agreed, release the payment to the seller. You’ll confirm with your Cleer PIN.\n\n*Confirm and release:*\n${this.link(`${page}?action=release`)}\n\nSomething wrong? Don’t release. Reply *PROBLEM* instead.` });
        else if (action === 'track') out.push({ text: `*Delivery · ${deal.shortCode}*\nStatus: ${STATUS_WORDS[deal.status] ?? deal.status}\n\n*Live tracking:*\n${this.link(`${page}?tab=delivery`)}` });
        else if (action === 'receipt') out.push({ text: `*Receipt · ${deal.shortCode}*\n${this.link(`${page}?action=receipt`)}` });
        else if (action === 'problem' || action === 'agent') { handoff = true; out.push(await this.problem(userId, deal)); } else if (action === 'decline') {
          show({ kind: 'buttons', header: `Deal ${deal.shortCode}`, body: '*Decline this deal?*\nThis can’t be undone.', options: [{ id: `wa_do:decline:${deal.id}`, title: 'Yes, decline' }, { id: `wa_deal:${deal.id}`, title: 'No, go back' }] });
        } else out.push(...await this.run(userId, action as 'accept' | 'remind', deal));
        // Remember which deal this was about, so a typed PROBLEM after it (as the release message invites) reaches it.
        if (!next) next = { step: 'menu', options: session?.options, dealId: deal.id };
        break;
      }
      case 'wa_do': {
        const deal = await this.ownDeal(id, userId);
        if (deal && arg === 'decline' && nextActions(deal, roleOf(deal, userId)!).includes('decline')) out.push(...await this.run(userId, 'decline', deal));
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
        out.push({ text: 'Sorry, we didn’t understand that. Choose an option below, or reply *AGENT* to chat with the Cleer team.' });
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
    return { text: ['*We’re on it*', `A Cleer team member will reply here about *${deal.shortCode}*. Please tell us what happened.`, '',
      paused ? 'We’ve paused the payment while we look into it. Until it’s sorted, don’t release the payment.' : 'Until it’s sorted, don’t release the payment.'].join('\n') };
  }

  private async ownDeal(id: string | undefined, userId: string) {
    if (!id || !/^[A-Za-z0-9-]{8,64}$/.test(id)) return null;
    const deal = await this.d.deal(id);
    return deal && roleOf(deal, userId) ? deal : null;
  }

  private async run(userId: string, action: 'accept' | 'decline' | 'remind', deal: Row): Promise<Outgoing[]> {
    try {
      return [{ text: await this.d.act(userId, action, deal) }];
    } catch (e: any) {
      const [, message] = String(e?.message ?? '').split('|');
      return [{ text: `${message && message.length < 200 ? message : 'That didn’t work.'}\n\n*Finish it in Cleer:*\n${this.link(`/agreements/details/${deal.id}`)}` }];
    }
  }
}
