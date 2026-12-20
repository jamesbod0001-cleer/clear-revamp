import { feeShares } from '../level-perks';
import type { WhatsAppInteractive } from '../termii-whatsapp';
import { naira } from './deals';
import { RULES } from '../rules';
import { parseAmount, type CreateDeps, type Payout } from './create-flow';

/**
 * A sale in one message (prototype v2, "Seller · create a deal and send it"): "Ankara dress 25000", one tap, and a
 * message to forward to the buyer. Nothing here decides what a valid deal is: the answers go to the app's own
 * createAgreement, exactly as "Start a deal" does. The deal is for goods, the buyer pays the Cleer fee, the money goes
 * to the seller's own saved account, and anyone the seller forwards the link to can pay. Everything else (services,
 * splitting the fee, naming the buyer) stays in "Start a deal".
 */
export type SaleDraft = { description?: string; amount?: number; payout?: Payout };
export type SaleReply = { text: string; interactive?: WhatsAppInteractive };
export type SaleResult = { replies: SaleReply[]; next: { step: string; draft: SaleDraft } | null;
  created?: { id: string; shortCode: string; amount: number }; /** No saved bank account yet: ask for it first. */ needsBank?: boolean };

const FOOTER = RULES.whatsapp.footer;
export const SALE_EXAMPLE = 'Example: Ankara dress 25000';
const DAYS = 7;
const lagosDate = (ms: number) => new Date(ms + 3600_000).toISOString().slice(0, 10);
const ask = (step: string, draft: SaleDraft, reply: SaleReply): SaleResult => ({ replies: [reply], next: { step, draft } });

export function saleStart(): SaleResult {
  return ask('q_item', {}, { text: `*What are you selling, and for how much?*\n${SALE_EXAMPLE}\n\n_Reply CANCEL to stop._` });
}

/** "Ankara dress 25000", "iPhone 12, ₦250,000", "2 bags of rice 85k" → what it is and the price (the last number). */
export function parseSale(text: string): { description: string; amount: number } | null {
  const t = text.normalize('NFKC').trim().replace(/\s+/g, ' ');
  const m = /^(.{2,120}?)[\s,:;–-]+((?:₦|ngn|n)?\s?\d[\d,.]*\s?(?:k|m|thousand|million)?(?:\s?naira)?)$/i.exec(t);
  if (!m) return null;
  const amount = parseAmount(m[2]);
  const description = m[1].replace(/[\s,:;–-]+$/, '').replace(/\b(for|at|@)$/i, '').trim();
  return amount && /\p{L}/u.test(description) ? { description, amount } : null;
}

export async function saleStep(step: string, draft: SaleDraft, text: string, choice: string | undefined, userId: string, d: CreateDeps): Promise<SaleResult> {
  const t = text.trim();
  if (choice === 'wa_q_cancel' || /^cancel[.! ]*$/i.test(t)) return { replies: [{ text: 'Nothing was created. Send *SELL* whenever you’re ready.' }], next: null };
  if (step === 'q_confirm' && choice === 'wa_q_change') return saleStart();

  if (step === 'q_confirm' && choice === 'wa_q_create' && draft.description && draft.amount && draft.payout) {
    const request = {
      agreement: { initiatorRole: 'RECIPIENT', amount: draft.amount, disbursementType: 'ONE_TIME', category: 'physical_goods', description: draft.description,
        expectedReleaseDate: lagosDate(d.now() + DAYS * 86400_000), recipientAccountNumber: draft.payout.accountNumber, recipientBankCode: draft.payout.bankCode },
      options: { feeBearer: 'SENDER' }, milestones: [],
    };
    let made: { id: string; shortCode: string; status: string };
    try { made = await d.create(userId, request); }
    catch (e: any) {
      const [, message] = String(e?.message ?? '').split('|');
      return { replies: [{ text: `The deal wasn’t created: ${message && message.length < 200 ? message : 'something went wrong.'}\nNothing was charged. Send *SELL* to try again.` }], next: null };
    }
    const link = new URL(`/a/${made.shortCode}`, d.webBase).href;
    return { created: { id: made.id, shortCode: made.shortCode, amount: draft.amount }, next: null, replies: [
      { text: `✅ *Ready.* You will receive *${naira(draft.amount)}*. The buyer pays the Cleer fee.\nForward the next message to your buyer.` },
      { text: `Pay safely for ${draft.description}, ${naira(draft.amount)}. Your money is held until you receive it and check it.\nTap to start: ${link}` },
      { text: 'I will message you the moment your buyer pays. Do not send anything until I say *PAID*. Trust that message, never a screenshot.' },
    ] };
  }

  const sale = parseSale(t);
  if (!sale) return ask('q_item', {}, { text: `Send what it is and the price together. ${SALE_EXAMPLE}\nThe least a deal can be is ${naira(RULES.minDealAmount)}.` });
  const payouts = await d.payouts(userId);
  if (!payouts.length) return { replies: [], next: { step: 'q_item', draft: {} }, needsBank: true };
  const payout = payouts[0];
  const fee = feeShares(sale.amount, 'SENDER').buyer;
  const body = [`*${sale.description}* · ${naira(sale.amount)}`,
    `You receive ${naira(sale.amount)} into ${payout.bankName} •••• ${payout.accountNumber.slice(-4)}.`,
    `The buyer pays ${naira(sale.amount + fee)} (the price and the ${naira(fee)} Cleer fee). Delivery is arranged when you send it.`].join('\n');
  return ask('q_confirm', { ...sale, payout }, { text: body, interactive: { kind: 'buttons', body, footer: FOOTER,
    options: [{ id: 'wa_q_create', title: 'Create the link' }, { id: 'wa_q_change', title: 'Change' }, { id: 'wa_q_cancel', title: 'Cancel' }] } });
}
