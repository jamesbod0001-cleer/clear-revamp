import type { WhatsAppInteractive } from '../termii-whatsapp';
import { deliveryPaymentBlock } from '../payment-eligibility';
import { nigerianState } from '../nigerian-states';
import { RULES } from '../rules';
import { naira } from './deals';

/**
 * Agree and pay inside the chat (prototype v2, "Buyer · agree and pay"; CEO, 20 Dec 2026): a buyer with a Cleer account
 * sends the seller's code, taps "Agree and pay", and gets a one-time bank account number in the chat. Card and USSD
 * stay on Cleer's page: card details are never typed into a chat.
 *
 * Nothing here decides whether money may be paid. Joining the deal is the app's own step (join-agreement) and the
 * account comes from the app's own payment call (flutterwave-proxy), both run as that buyer, so the ID rule, the daily
 * limit, the price check and "is this deal payable" are the app's. The bank's confirmation still arrives through the
 * payment webhook, which sends the "Paid · held safely" message; a screenshot proves nothing.
 *
 * Delivery in the chat (CEO, 20 Dec 2026): where the seller offered a courier, the buyer types their address, sees the
 * couriers' prices (the app's own price check, delivery-action prequote) and picks one (selectQuote) before the account
 * is issued, so the total they pay is the total they saw. Asking for prices books nothing and charges nothing.
 */
type Row = Record<string, any>;
export type PayQuote = { label: string; service?: string; price: number; etaHours?: number | null; token: string };
export type PayReply = { text: string; interactive?: WhatsAppInteractive };
export type PayResult = { replies: PayReply[]; next: { step: string; draft: Row } | null };
export type PayAccount = { accountNumber: string; bankName: string; /** ISO time the account stops working. */ expiresAt?: string; /** What the bank expects, when the provider says. */ amount?: number };
export interface PayDeps {
  /** Joins the seller's deal as this buyer (or returns it if they already have). Throws "CODE|message" as the app does. */
  join(userId: string, shortCode: string): Promise<string>;
  deal(id: string): Promise<Row | null>;
  /** What the buyer pays in all: the deal amount plus their share of the payment fee. */
  total(deal: Row): number;
  /** The buyer's payment profile with the provider, made on first use. */
  customer(userId: string): Promise<string>;
  account(userId: string, deal: Row, customerId: string, total: number, reference: string): Promise<PayAccount>;
  /** Courier prices to this address for this deal, cheapest first, as the app shows them. Absent: delivery stays on the page. */
  quotes?(userId: string, dealId: string, dropoff: { address: string; state: string; phone: string }): Promise<PayQuote[]>;
  /** Commits the price the buyer picked to the deal. */
  choose?(userId: string, dealId: string, token: string): Promise<void>;
  limit(name: string, subject: string, max: number, windowSec: number): Promise<boolean>;
  webBase: string;
  now?: () => number;
}

/** The app's own reference shape (ReferenceGenerator): eight characters of the deal id, then the last eight digits of the time. */
export const payReference = (dealId: string, at: number) => `${dealId.replace(/[^a-zA-Z0-9]/g, '').slice(0, 8)}${String(at).slice(-8)}`;

/** Lagos is UTC+1 all year. */
function lagosTime(iso: string | undefined): string {
  const at = Date.parse(String(iso ?? ''));
  if (!Number.isFinite(at)) return '';
  const d = new Date(at + 3_600_000), h = d.getUTCHours(), m = d.getUTCMinutes();
  return `${h % 12 || 12}:${String(m).padStart(2, '0')} ${h < 12 ? 'am' : 'pm'}`;
}

// "CODE|words for the customer". A refusal that carries only its code (NOT_FOUND|NOT_FOUND) has no words to show.
const refusal = (e: any) => { const m = /^([A-Z_0-9]+)\|(.{1,200})$/s.exec(String(e?.message ?? '')); return m && !/^[A-Z_0-9]+$/.test(m[2]) ? { code: m[1], message: m[2] } : null; };

const FOOTER = RULES.whatsapp.footer;
const ADDRESS_EXAMPLE = 'Example: 12 Allen Avenue, Ikeja, Lagos';
const askAddress = (draft: Row, lead: string): PayResult => ({ next: { step: 'p_addr', draft }, replies: [{ text: [lead,
  `Send the street, the area and the state in one message, with commas between them. ${ADDRESS_EXAMPLE}`, '',
  'The rider will call this WhatsApp number. Reply *CANCEL* to stop.'].join('\n') }] });
const eta = (h: number | null | undefined) => !Number.isFinite(h) || !h ? '' : h <= 24 ? 'within about a day' : `about ${Math.ceil(h / 24)} days`;

/** The three messages that carry the one-time account. `deal` is read fresh, so its total is the one the buyer pays. */
async function issue(userId: string, shortCode: string, deal: Row, d: PayDeps, page: string): Promise<PayReply[]> {
  const total = d.total(deal);
  const account = await d.account(userId, deal, await d.customer(userId), total, payReference(deal.id, (d.now ?? Date.now)()));
  const send = Number.isFinite(account.amount) && account.amount! >= total ? account.amount! : total;
  const until = lagosTime(account.expiresAt);
  return [
    { text: [`*Agreed. Pay ${naira(send)} by bank transfer*`, `${String(deal.description ?? '').slice(0, 80)} · ${shortCode}`, '',
      `Bank: *${account.bankName || 'shown by your bank app'}*`, 'Account number: in the next message, so it is easy to copy.',
      `This account is for this payment only${until ? ` and works until ${until}` : ''}.`].join('\n') },
    { text: account.accountNumber },
    { text: [`Send exactly *${naira(send)}*, fees included. I’ll confirm here the moment the bank tells us. No screenshot needed.`,
      'Your money is held until you receive the item and check it.', '', `Prefer card or USSD? ${page}`].join('\n') },
  ];
}

function refused(e: any, link: string): PayReply[] {
  const r = refusal(e);
  if (!r) {
    console.warn('WhatsApp pay step failed.', { reason: String(e?.message ?? '').slice(0, 80) });
    return [{ text: ['That didn’t go through just now. Nothing was charged.', `Try again in a minute, or open it on Cleer: ${link}`].join('\n') }];
  }
  const needsId = /LIMIT|KYC|IDENTITY|VERIF/.test(r.code);
  return [{ text: [r.message, needsId ? 'Send *ID* to confirm who you are, then send the code again.' : `You can also open it on Cleer: ${link}`].join('\n') }];
}

/** `known`: the deal's id when this buyer made it themselves (a shop order in the chat), so there is nothing to join. */
export async function payInChat(userId: string, shortCode: string, d: PayDeps, known?: string): Promise<PayResult> {
  const page = (id: string) => `${d.webBase}/agreements/details/${id}?action=pay`;
  const say = (text: string): PayResult => ({ replies: [{ text }], next: null });
  if (!(await d.limit('waPayAccount', userId, 6, 3600))) return say('Too many tries just now. Try again in an hour, or reply *AGENT*.');
  let dealId = '';
  try {
    dealId = known ?? await d.join(userId, shortCode);
    const deal = dealId ? await d.deal(dealId) : null;
    if (!deal || deal.senderId !== userId) return say(`I couldn’t open deal *${shortCode}* for you. Check the code with the seller, or reply *AGENT*.`);
    if (deal.status !== 'AWAITING_FUNDING') return say(`Deal *${shortCode}* isn’t waiting for payment any more. Send *MENU* → My deals to see it.`);
    const block = deliveryPaymentBlock(deal);
    // The seller offered a courier from their pickup point: the address and the price are settled here, in the chat.
    if (block === 'DELIVERY_ADDRESS_NEEDED' && d.quotes && d.choose && deal.deliveryPickup && deal.goodsDestination !== 'shippedAbroad') {
      return askAddress({ code: shortCode, dealId: deal.id }, '*You’re in. Where should it be delivered?*');
    }
    if (block) {
      return say(['*You’re in. One step before you pay*', block === 'DELIVERY_NOT_CHOSEN'
        ? 'The seller is choosing how to deliver it. You’ll see the delivery price before you pay; send the code again once they have.'
        : `${String(deal.description ?? 'This item').slice(0, 80)} is delivered to you, so add where it should go and see the delivery price here:\n${page(deal.id)}`].join('\n'));
    }
    return { replies: await issue(userId, shortCode, deal, d, page(deal.id)), next: null };
  } catch (e: any) {
    return { replies: refused(e, dealId ? page(dealId) : `${d.webBase}/a/${shortCode}`), next: null };
  }
}

/** The buyer's answers while choosing delivery: the address (p_addr), then one of the prices (p_quote). */
export async function payStep(step: string, draft: Row, text: string, choice: string | undefined, userId: string, number: string, d: PayDeps): Promise<PayResult> {
  const code = String(draft.code ?? ''), dealId = String(draft.dealId ?? '');
  const page = `${d.webBase}/agreements/details/${dealId}?action=pay`;
  const t = text.trim();
  if (/^cancel[.! ]*$/i.test(t) || choice === 'wa_p_cancel') return { replies: [{ text: `Okay. Deal *${code}* is still open: send the code again when you’re ready.` }], next: null };
  if (!d.quotes || !d.choose || !code || !dealId) return { replies: [{ text: `Open it on Cleer: ${page}` }], next: null };
  try {
    if (step === 'p_quote' && choice !== 'wa_p_addr') {
      const picked = /^wa_p_q:(\d)$/.exec(choice ?? '');
      const q = picked ? (draft.quotes as PayQuote[] | undefined)?.[Number(picked[1])] : undefined;
      if (!q) return { replies: [{ text: 'Choose one of the delivery prices above by its number, or reply *CANCEL*.' }], next: { step, draft } };
      await d.choose(userId, dealId, q.token);
      const deal = await d.deal(dealId);
      if (!deal || deal.senderId !== userId || deal.status !== 'AWAITING_FUNDING') return { replies: [{ text: `Deal *${code}* isn’t waiting for payment any more. Send *MENU* → My deals to see it.` }], next: null };
      return { replies: [{ text: `Delivery added: ${q.label} · ${naira(q.price)}.` }, ...await issue(userId, code, deal, d, page)], next: null };
    }
    if (step === 'p_quote') return askAddress({ code, dealId }, '*Where should it be delivered?*');
    // One message: street, area, State.
    const parts = t.split(',').map(x => x.trim()).filter(Boolean);
    const state = parts.length > 1 ? nigerianState(parts.at(-1)!) : null;
    const address = parts.slice(0, -1).join(', ').slice(0, 160);
    if (!state || address.length < 8) return askAddress({ code, dealId }, 'I need the street, the area and the state.');
    if (!(await d.limit('waPayQuotes', userId, 10, 3600))) return { replies: [{ text: 'Too many price checks just now. Try again later, or reply *AGENT*.' }], next: null };
    const quotes = (await d.quotes(userId, dealId, { address, state, phone: number })).filter(q => q.token && q.price > 0).slice(0, 5);
    if (!quotes.length) {
      return { replies: [{ text: ['No courier gave a price to that address just now.', 'Send the address again with the nearest main road or area, or agree another way to get it with the seller.',
        '', `You can also check on Cleer: ${page}`].join('\n') }], next: { step: 'p_addr', draft: { code, dealId } } };
    }
    const body = [`*Delivery to ${address}, ${state}*`, 'Choose a courier. The price is added to your total, and Cleer books the rider once you have paid.'].join('\n');
    const card: WhatsAppInteractive = { kind: 'list', body, button: 'See prices', footer: FOOTER, sections: [{ title: 'Delivery', options: [
      ...quotes.map((q, i) => ({ id: `wa_p_q:${i}`, title: `${q.label} · ${naira(q.price)}`.slice(0, 24), description: [q.service, eta(q.etaHours)].filter(Boolean).join(' · ').slice(0, 72) })),
      { id: 'wa_p_addr', title: 'Change the address', description: 'Type it again' }] }] };
    return { replies: [{ text: body, interactive: card }], next: { step: 'p_quote', draft: { code, dealId, quotes } } };
  } catch (e: any) {
    // A price that has run out, or an address the couriers refuse: the app's own words, then the address again.
    const said = refused(e, page);
    return { replies: said, next: refusal(e) ? { step: 'p_addr', draft: { code, dealId } } : null };
  }
}
