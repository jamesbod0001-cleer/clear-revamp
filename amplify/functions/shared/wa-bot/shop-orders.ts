import { createHash, randomInt } from 'node:crypto';
import { RULES } from '../rules';
import { listingAmount as parseAmount } from './photo-listing';
import type { WaSession } from './store';

/**
 * Buying from a shop in the chat, after SHOP <handle> showed its numbered items:
 *   ORDER 2            — the app's own "Buy safely" (storefront-action buyListing, as the buyer): the price is read from
 *                        the shop, never from the chat, and the deal waits for payment as any other.
 *   OFFER 2 15000      — an offer to the seller below the shown price. The seller is told (an activity: the app and their
 *                        WhatsApp) and answers ACCEPT, COUNTER 17000 or DECLINE. Both money-free; a YES confirms the
 *                        seller's ACCEPT and COUNTER, since each one makes or promises a deal in the seller's name.
 *   Buyer, after a counter: ACCEPT or DECLINE.
 * An agreed offer becomes a deal through the app's createAgreement, made as the seller to the buyer's number, with the
 * seller's own saved payout account. Nothing here takes or releases money: the buyer pays from My deals as usual.
 *
 * Cleer has no offers model for shop items (the only offers in the app are shops answering a buyer's Wanted post), so
 * an offer lives in the chat store (WAOFFER#<ref>, 48 hours). Item stock is not reserved by an offer.
 */
type Row = Record<string, any>;
export const OFFER_TTL_SEC = 48 * 3600;
export const OFFER_RULES = { perBuyerDay: 10, perSellerDay: 30, minShare: 0.3 } as const;

export type OrderRequest =
  | { kind: 'order'; n: number } | { kind: 'offer'; n: number; price: number | null }
  | { kind: 'answer'; verb: 'accept' | 'decline' | 'counter'; ref?: string; price?: number | null } | { kind: 'confirm'; yes: boolean };

export interface OrderDeps {
  store: { putRecord(id: string, item: Record<string, unknown>, ttlSec: number): Promise<void>; record(id: string): Promise<Row | null>; moveRecord(id: string, from: string, patch: Record<string, unknown>): Promise<boolean> };
  limit(name: string, subject: string, max: number, windowSec: number): Promise<boolean>;
  listing(id: string): Promise<Row | null>;
  /** storefront-action buyListing as this buyer. Throws "CODE|message" refusals as in the app. */
  buy(userId: string, payload: Record<string, unknown>): Promise<{ id: string }>;
  deal(id: string): Promise<Row | null>;
  /** A deal at the agreed price, created as the seller (createAgreement) for the buyer's number. */
  createAsSeller(sellerId: string, input: { buyerId: string; item: string; amount: number }): Promise<{ id: string; shortCode: string }>;
  /** Tells someone (Cleer activity: the app, and their WhatsApp if connected). */
  notify(userId: string, heading: string, text: string): Promise<void>;
  firstName(userId: string): Promise<string>;
  webBase: string;
  now?: () => number;
}

const REF = /^[A-Z0-9]{6}$/;
const MONEY = (n: number) => '₦' + Math.round(n).toLocaleString('en-NG');
const uuidFrom = (s: string) => { const h = createHash('sha256').update(s).digest('hex'); return `${h.slice(0, 8)}-${h.slice(8, 12)}-4${h.slice(13, 16)}-a${h.slice(17, 20)}-${h.slice(20, 32)}`; };
const newRef = () => Array.from({ length: 6 }, () => 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'[randomInt(0, 32)]).join('');
const refusal = (e: any, fallback: string) => { const m = /^[A-Z_]+\|(.{1,200})$/s.exec(String(e?.message ?? '')); return m && !/^[A-Z_]+$/.test(m[1]) ? m[1] : fallback; };

export function orderRequest(text: string, session: WaSession | null): OrderRequest | null {
  const t = text.normalize('NFKC').trim().replace(/[.!]+$/, '').replace(/\s+/g, ' ');
  if (t.length > 60) return null;
  if (session?.step === 'ord_confirm') {
    if (/^(yes|y|ok|okay|confirm|oya|sure)$/i.test(t)) return { kind: 'confirm', yes: true };
    if (/^(no|n|cancel)$/i.test(t)) return { kind: 'confirm', yes: false };
  }
  const items = session?.step === 'shop_scope' && Array.isArray(session.draft?.items);
  const order = /^(?:order|buy|i go buy|i want buy) (\d)$/i.exec(t);
  if (order && items) return { kind: 'order', n: Number(order[1]) };
  const offer = /^offer (\d) (.{1,20})$/i.exec(t);
  if (offer && items) return { kind: 'offer', n: Number(offer[1]), price: parseAmount(offer[2]) };
  const answer = /^(accept|decline|counter)(?: ([A-Z0-9]{6}))?(?: (.{1,20}))?$/i.exec(t);
  if (answer) {
    const verb = answer[1].toLowerCase() as 'accept' | 'decline' | 'counter';
    if (verb !== 'counter' && answer[3]) return null;
    return { kind: 'answer', verb, ref: answer[2]?.toUpperCase(), ...(verb === 'counter' ? { price: answer[3] ? parseAmount(answer[3]) : null } : {}) };
  }
  return null;
}

type Out = { text: string; session: WaSession | null; dealId?: string };
const livePrice = (l: Row, now: number) => typeof l.priceDropAmount === 'number' && l.priceDropAmount >= 100 && l.priceDropAmount < l.price && Date.parse(l.priceDropEndsAt) > now ? l.priceDropAmount : l.price;
const buyable = (l: Row | null) => !!l && l.active === true && (l.stock == null || l.stock > 0) && !l.bookingStartsAt && l.priceKind !== 'QUOTE' && typeof l.price === 'number' && l.price > 0;

export async function orderTurn(r: OrderRequest, userId: string, number: string, messageId: string, session: WaSession | null, d: OrderDeps): Promise<Out> {
  const now = (d.now ?? Date.now)();
  const keep = session;
  if (r.kind === 'order' || r.kind === 'offer') {
    const id = (session?.draft?.items as unknown[])[r.n - 1];
    if (typeof id !== 'string') return { text: `There is no item ${r.n} in the list I sent. Send *SHOP <handle>* again to see it.`, session: keep };
    const l = await d.listing(id);
    if (!buyable(l) || l!.ownerId === userId) return { text: 'That item can’t be bought here right now. Open the shop page to check it.', session: keep };
    const price = livePrice(l!, now);
    if (r.kind === 'order') {
      try {
        const made = await d.buy(userId, { listingId: l!.id, quantity: 1, expectedUnitPrice: price, expectedPreOrderDate: l!.preOrderDeliveryDate ?? null,
          expectedBookingStartsAt: null, requestId: uuidFrom(`wa-order:${number}:${messageId}`) });
        const deal = await d.deal(made.id);
        return { text: [`*Order started: ${String(l!.title).slice(0, 60)}*`, `${MONEY(price)} · deal *${deal?.shortCode ?? ''}*`,
          'Your money is held safely until you have the item.', '', 'Next: pay. Reply *MENU* → *My deals* → this deal → *Pay now*, or open:',
          new URL(`/agreements/details/${made.id}?action=pay`, d.webBase).href].join('\n'), session: { step: 'menu', dealId: made.id }, dealId: made.id };
      } catch (e) { return { text: `${refusal(e, 'The order didn’t go through.')} Nothing was paid.`, session: keep }; }
    }
    if (r.price == null) return { text: 'Send your price in naira, like *OFFER 1 15000*.', session: keep };
    if (r.price >= price) return { text: `That is not below the price (${MONEY(price)}). Send *ORDER ${r.n}* to buy at that price.`, session: keep };
    if (r.price < Math.max(RULES.orders.listingMinPrice, price * OFFER_RULES.minShare)) return { text: `That offer is too low for this item. Try a price closer to ${MONEY(price)}.`, session: keep };
    if (!(await d.limit('waOfferBuyer', userId, OFFER_RULES.perBuyerDay, 86_400)) || !(await d.limit('waOfferSeller', l!.ownerId, OFFER_RULES.perSellerDay, 86_400))) {
      return { text: 'Too many offers today. Try again tomorrow, or *ORDER* at the shown price.', session: keep };
    }
    const ref = newRef();
    await d.store.putRecord(`WAOFFER#${ref}`, { ref, buyerId: userId, sellerId: l!.ownerId, listingId: l!.id, title: String(l!.title).slice(0, 80), price: r.price, listPrice: price, status: 'OPEN', at: new Date(now).toISOString() }, OFFER_TTL_SEC);
    await d.store.putRecord(`WAOFFERLAST#${l!.ownerId}`, { ref }, OFFER_TTL_SEC);
    const buyer = (await d.firstName(userId).catch(() => '')) || 'A buyer';
    await d.notify(l!.ownerId, `Offer: ${MONEY(r.price)} for ${String(l!.title).slice(0, 40)}`,
      `${buyer} offered ${MONEY(r.price)} (your price ${MONEY(price)}). Reply ACCEPT, COUNTER <price> or DECLINE in the Cleer WhatsApp chat. Offer ${ref}, open 48 hours.`);
    return { text: `*Offer sent: ${MONEY(r.price)} for ${String(l!.title).slice(0, 60)}*\nI’ll tell you here when the seller answers (offer ${ref}, open 48 hours). Nothing is paid until you agree a deal and pay it.`, session: null };
  }

  if (r.kind === 'confirm') {
    const pending = session?.draft as { ref?: string; verb?: string; price?: number; at?: number } | undefined;
    if (!r.yes || !pending?.ref || !(now - Number(pending.at) < 10 * 60_000)) return { text: r.yes ? 'That question has timed out. Send your answer again.' : 'OK, nothing was sent.', session: null };
    const o = await d.store.record(`WAOFFER#${pending.ref}`);
    if (!o || o.sellerId !== userId || o.status !== 'OPEN') return { text: 'That offer is no longer open.', session: null };
    if (pending.verb === 'counter' && typeof pending.price === 'number') {
      if (!(await d.store.moveRecord(`WAOFFER#${o.ref}`, 'OPEN', { status: 'COUNTERED', counter: pending.price }))) return { text: 'That offer is no longer open.', session: null };
      await d.store.putRecord(`WAOFFERLAST#${o.buyerId}`, { ref: o.ref }, OFFER_TTL_SEC);
      await d.notify(o.buyerId, `Counter-offer: ${MONEY(pending.price)} for ${o.title}`, `The seller can do ${MONEY(pending.price)} (you offered ${MONEY(o.price)}). Reply ACCEPT or DECLINE in the Cleer WhatsApp chat. Offer ${o.ref}.`);
      return { text: `*Counter-offer sent: ${MONEY(pending.price)}.* If the buyer accepts, the deal is made at that price for them to pay.`, session: null };
    }
    return agree(o, o.price, 'OPEN', d, 'seller');
  }

  // ACCEPT / DECLINE / COUNTER: the named offer, or the latest one waiting on this person.
  const ref = r.ref ?? (await d.store.record(`WAOFFERLAST#${userId}`))?.ref;
  const o = typeof ref === 'string' && REF.test(ref) ? await d.store.record(`WAOFFER#${ref}`) : null;
  const sellerTurn = o?.status === 'OPEN' && o.sellerId === userId, buyerTurn = o?.status === 'COUNTERED' && o.buyerId === userId;
  if (!o || !(sellerTurn || buyerTurn)) return { text: 'There is no offer waiting for your answer.', session: keep };
  if (r.verb === 'decline') {
    if (!(await d.store.moveRecord(`WAOFFER#${o.ref}`, o.status, { status: 'DECLINED' }))) return { text: 'That offer is no longer open.', session: keep };
    await d.notify(sellerTurn ? o.buyerId : o.sellerId, `Offer declined: ${o.title}`, sellerTurn ? `The seller declined your ${MONEY(o.price)} offer. You can still order at the shop’s price.` : `The buyer declined your ${MONEY(o.counter)} counter-offer.`);
    return { text: 'Offer declined. I’ve told them.', session: keep };
  }
  if (buyerTurn) {
    if (r.verb === 'counter') return { text: 'Reply *ACCEPT* to take the seller’s price, or *DECLINE*.', session: keep };
    return agree(o, o.counter, 'COUNTERED', d, 'buyer');
  }
  if (r.verb === 'counter') {
    if (r.price == null || !(r.price > o.price) || r.price < RULES.orders.listingMinPrice) return { text: `Send your price above the buyer’s ${MONEY(o.price)}, like *COUNTER ${Math.round(Math.min(o.listPrice, o.price * 1.1))}*.`, session: keep };
    return { text: `*Send a counter-offer of ${MONEY(r.price)}* for ${o.title}? If the buyer accepts, a deal is made at that price in your name.\n\nReply *YES* to send it, or *NO*.`,
      session: { step: 'ord_confirm', draft: { ref: o.ref, verb: 'counter', price: r.price, at: now } } };
  }
  return { text: `*Accept ${MONEY(o.price)}* for ${o.title}? A deal is made at that price in your name for the buyer to pay, paid into your saved bank account.\n\nReply *YES* to accept, or *NO*.`,
    session: { step: 'ord_confirm', draft: { ref: o.ref, verb: 'accept', at: now } } };
}

/** The agreed price becomes a deal, made once: the offer is moved first, so two answers can't make two deals. */
async function agree(o: Row, amount: number, from: string, d: OrderDeps, who: 'seller' | 'buyer'): Promise<Out> {
  if (!(await d.store.moveRecord(`WAOFFER#${o.ref}`, from, { status: 'ACCEPTED' }))) return { text: 'That offer is no longer open.', session: null };
  let made: { id: string; shortCode: string };
  try { made = await d.createAsSeller(o.sellerId, { buyerId: o.buyerId, item: o.title, amount }); }
  catch (e) {
    await d.store.moveRecord(`WAOFFER#${o.ref}`, 'ACCEPTED', { status: from });
    return { text: `${refusal(e, 'The deal couldn’t be made just now.')} The offer is still open: try again in a minute.`, session: null };
  }
  await d.notify(who === 'seller' ? o.buyerId : o.sellerId, `Offer agreed: ${MONEY(amount)} for ${o.title}`,
    who === 'seller' ? `The seller accepted. Deal ${made.shortCode} is ready for you to accept and pay; your money is held safely until you have the item.`
      : `The buyer accepted your price. Deal ${made.shortCode} waits for their payment. Don’t send the item before they pay.`);
  return { text: who === 'seller' ? `✅ *Deal ${made.shortCode} made at ${MONEY(amount)}.* The buyer has been told to pay. Don’t send the item before they pay.`
    : `✅ *Deal ${made.shortCode} made at ${MONEY(amount)}.* Pay it from *MENU* → *My deals*; your money is held safely until you have the item.`, session: null, dealId: made.id };
}
