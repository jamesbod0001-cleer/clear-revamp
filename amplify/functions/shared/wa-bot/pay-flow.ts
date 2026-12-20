import { deliveryPaymentBlock } from '../payment-eligibility';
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
 */
type Row = Record<string, any>;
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

const refusal = (e: any) => { const m = /^([A-Z_0-9]+)\|(.{1,200})$/s.exec(String(e?.message ?? '')); return m ? { code: m[1], message: m[2] } : null; };

export async function payInChat(userId: string, shortCode: string, d: PayDeps): Promise<{ text: string }[]> {
  const page = (id: string) => `${d.webBase}/agreements/details/${id}?action=pay`;
  const offer = `${d.webBase}/a/${shortCode}`;
  if (!(await d.limit('waPayAccount', userId, 6, 3600))) return [{ text: 'Too many tries just now. Try again in an hour, or reply *AGENT*.' }];
  let dealId = '';
  try {
    dealId = await d.join(userId, shortCode);
    const deal = dealId ? await d.deal(dealId) : null;
    if (!deal || deal.senderId !== userId) return [{ text: `I couldn’t open deal *${shortCode}* for you. Check the code with the seller, or reply *AGENT*.` }];
    if (deal.status !== 'AWAITING_FUNDING') return [{ text: `Deal *${shortCode}* isn’t waiting for payment any more. Send *MENU* → My deals to see it.` }];
    // Delivery to an address is priced before paying, and choosing it is not in the chat yet.
    if (deliveryPaymentBlock(deal)) {
      return [{ text: ['*You’re in. One step before you pay*', `${String(deal.description ?? 'This item').slice(0, 80)} is delivered to you, so add where it should go and see the delivery price here:`, page(deal.id), '',
        'Then pay on that page, or send the code here again to pay by bank transfer in this chat.'].join('\n') }];
    }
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
        'Your money is held until you receive the item and check it.', '', `Prefer card or USSD? ${page(deal.id)}`].join('\n') },
    ];
  } catch (e: any) {
    const r = refusal(e);
    if (!r) { console.warn('WhatsApp pay account not issued.', { reason: String(e?.message ?? '').slice(0, 80) }); }
    const link = dealId ? page(dealId) : offer;
    if (!r) return [{ text: ['I couldn’t get a bank account for this payment just now. Nothing was charged.', `Try again in a minute, or pay on Cleer: ${link}`].join('\n') }];
    const needsId = /LIMIT|KYC|IDENTITY|VERIF/.test(r.code);
    return [{ text: [r.message, needsId ? 'Send *ID* to confirm who you are, then send the code again.' : `You can also open it on Cleer: ${link}`].join('\n') }];
  }
}
