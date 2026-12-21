import { feeShares } from '../level-perks';
import type { WhatsAppInteractive } from '../termii-whatsapp';
import { naira } from './deals';
import { RULES } from '../rules';
import { parseAmount, type CreateDeps, type Payout } from './create-flow';
import { nigerianState } from '../nigerian-states';
import { sellerPromiseLines } from './seller-promise';

/**
 * A sale in one message (prototype v2, "Seller · create a deal and send it"): "Ankara dress 25000", one tap, and a
 * message to forward to the buyer. Nothing here decides what a valid deal is: the answers go to the app's own
 * createAgreement, exactly as "Start a deal" does. The deal is for goods, the buyer pays the Cleer fee, the money goes
 * to the seller's own saved account, and anyone the seller forwards the link to can pay. Everything else (services,
 * splitting the fee, naming the buyer) stays in "Start a deal".
 *
 * Delivery follows the prototype (CEO, 20 Dec 2026): "How will it reach the buyer?" with three answers, which map onto
 * what the app's create already takes: a courier Cleer books (the seller's pickup address and parcel size, the buyer
 * adds their address and the delivery price before paying), the seller's own rider, or meeting in person.
 */
export type SaleDelivery = 'courier' | 'self' | 'meet';
export type SaleDraft = { description?: string; amount?: number; payout?: Payout; delivery?: SaleDelivery; pickup?: { address: string; state: string }; weightKg?: number };
export type SaleReply = { text: string; interactive?: WhatsAppInteractive };
export type SaleResult = { replies: SaleReply[]; next: { step: string; draft: SaleDraft } | null;
  created?: { id: string; shortCode: string; amount: number }; /** No saved bank account yet: ask for it first. */ needsBank?: boolean };

const FOOTER = RULES.whatsapp.footer;
export const SALE_EXAMPLE = 'Example: Ankara dress 25000';
const DAYS = 7;
/** The parcel sizes the app offers, by packed weight. */
const SIZES: Record<string, [string, number]> = { s: ['Small · up to 1 kg', 1], m: ['Medium · up to 3.5 kg', 3.5], l: ['Large · up to 8 kg', 8] };
export const PICKUP_EXAMPLE = 'Example: 12 Herbert Macaulay Way, Yaba, Lagos';
const lagosDate = (ms: number) => new Date(ms + 3600_000).toISOString().slice(0, 10);
const ask = (step: string, draft: SaleDraft, reply: SaleReply): SaleResult => ({ replies: [reply], next: { step, draft } });

export function saleStart(): SaleResult {
  return ask('q_item', {}, { text: `${sellerPromiseLines().join('\n')}\n\n*What are you selling, and for how much?*\n${SALE_EXAMPLE}\n\n_Reply CANCEL to stop._` });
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

  if (step === 'q_confirm' && choice === 'wa_q_create' && draft.description && draft.amount && draft.payout && draft.delivery
      && (draft.delivery !== 'courier' || (draft.pickup && draft.weightKg))) {
    const request = {
      agreement: { initiatorRole: 'RECIPIENT', amount: draft.amount, disbursementType: 'ONE_TIME', category: 'physical_goods', description: draft.description,
        expectedReleaseDate: lagosDate(d.now() + DAYS * 86400_000), recipientAccountNumber: draft.payout.accountNumber, recipientBankCode: draft.payout.bankCode },
      options: { feeBearer: 'SENDER',
        ...(draft.delivery === 'courier' && draft.pickup && draft.weightKg ? { courier: { pickup: { ...draft.pickup, phone: `+${d.ownNumber.replace(/\D/g, '')}` }, weightKg: draft.weightKg } } : {}),
        ...(draft.delivery === 'self' ? { selfDelivery: true } : {}) },
      milestones: [],
    };
    let made: { id: string; shortCode: string; status: string };
    try { made = await d.create(userId, request); }
    catch (e: any) {
      const [, message] = String(e?.message ?? '').split('|');
      return { replies: [{ text: `The deal wasn’t created: ${message && message.length < 200 ? message : 'something went wrong.'}\nNothing was charged. Send *SELL* to try again.` }], next: null };
    }
    const link = new URL(`/a/${made.shortCode}`, d.webBase).href;
    return { created: { id: made.id, shortCode: made.shortCode, amount: draft.amount }, next: null, replies: [
      { text: `✅ *Ready.* You will receive *${naira(draft.amount)}*. The buyer pays ${draft.delivery === 'courier' ? 'delivery and the Cleer fee' : 'the Cleer fee'}.\nForward the next message to your buyer.` },
      { text: `Pay safely for ${draft.description}, ${naira(draft.amount)}. Your money is held until you receive it and check it.\nTap to start: ${link}` },
      { text: 'I will message you the moment your buyer pays. Do not send anything until I say *PAID*. Trust that message, never a screenshot.' },
    ] };
  }

  const review = (dr: SaleDraft): SaleResult => {
    const fee = feeShares(dr.amount!, 'SENDER').buyer;
    const how = dr.delivery === 'courier' ? `A rider Cleer books collects it from ${dr.pickup!.address}, ${dr.pickup!.state}. The buyer adds their address and the delivery price before paying.`
      : dr.delivery === 'self' ? 'You send it with your own rider.' : 'You and the buyer meet in person.';
    const body = [`*${dr.description}* · ${naira(dr.amount!)}`,
      `You receive ${naira(dr.amount!)} into ${dr.payout!.bankName} •••• ${dr.payout!.accountNumber.slice(-4)}.`,
      `The buyer pays ${naira(dr.amount! + fee)} (the price and the ${naira(fee)} Cleer fee)${dr.delivery === 'courier' ? ', plus delivery' : ''}.`, how].join('\n');
    return ask('q_confirm', dr, { text: body, interactive: { kind: 'buttons', body, footer: FOOTER,
      options: [{ id: 'wa_q_create', title: 'Create the link' }, { id: 'wa_q_change', title: 'Change' }, { id: 'wa_q_cancel', title: 'Cancel' }] } });
  };
  const askPickup = (dr: SaleDraft, lead = '*Where should the rider collect it?*'): SaleResult =>
    ask('q_pickup', dr, { text: `${lead}\nType the street, area and state. ${PICKUP_EXAMPLE}` });

  // How will it reach the buyer?
  if (step === 'q_dlv' && draft.description && draft.amount && draft.payout) {
    const pick = choice?.startsWith('wa_q_dlv:') ? choice.slice(9) : /rider|courier|cleer/i.test(t) && !/own|my/i.test(t) ? 'courier' : /own|my/i.test(t) ? 'self' : /meet|person|pick ?up/i.test(t) ? 'meet' : '';
    if (pick === 'courier') return askPickup({ ...draft, delivery: 'courier' });
    if (pick === 'self' || pick === 'meet') return review({ ...draft, delivery: pick });
  }
  if (step === 'q_pickup' && draft.delivery === 'courier') {
    const parts = t.split(',').map(x => x.trim()).filter(Boolean);
    const state = parts.length > 1 ? nigerianState(parts.at(-1)!) : null;
    const address = parts.slice(0, -1).join(', ');
    if (!state || address.length < 8) return askPickup(draft, 'I need the street, the area and the state, with commas between them.');
    const body = '*How big is the parcel?*';
    return ask('q_size', { ...draft, pickup: { address: address.slice(0, 160), state } }, { text: body, interactive: { kind: 'buttons', body, footer: FOOTER,
      options: Object.entries(SIZES).map(([k, [title]]) => ({ id: `wa_q_size:${k}`, title: title.slice(0, 20) })) } });
  }
  if (step === 'q_size' && draft.pickup) {
    const size = SIZES[choice?.startsWith('wa_q_size:') ? choice.slice(10) : /small/i.test(t) ? 's' : /medium/i.test(t) ? 'm' : /large|big/i.test(t) ? 'l' : ''];
    if (size) return review({ ...draft, weightKg: size[1] });
  }
  if (step !== 'q_item' && draft.description && draft.amount && draft.payout && !parseSale(t)) {
    // An answer that fits none of the buttons: ask the delivery question again rather than guess.
    return deliveryAsk(draft);
  }

  const sale = parseSale(t);
  if (!sale) return ask('q_item', {}, { text: `Send what it is and the price together. ${SALE_EXAMPLE}\nThe least a deal can be is ${naira(RULES.minDealAmount)}.` });
  const payouts = await d.payouts(userId);
  if (!payouts.length) return { replies: [], next: { step: 'q_item', draft: {} }, needsBank: true };
  return deliveryAsk({ ...sale, payout: payouts[0] });
}

function deliveryAsk(draft: SaleDraft): SaleResult {
  const body = `*${draft.description}* · ${naira(draft.amount!)}\nHow will it reach the buyer?`;
  return ask('q_dlv', { description: draft.description, amount: draft.amount, payout: draft.payout }, { text: body, interactive: { kind: 'buttons', body, footer: FOOTER,
    options: [{ id: 'wa_q_dlv:courier', title: 'Cleer books a rider' }, { id: 'wa_q_dlv:self', title: 'My own rider' }, { id: 'wa_q_dlv:meet', title: 'We meet in person' }] } });
}
