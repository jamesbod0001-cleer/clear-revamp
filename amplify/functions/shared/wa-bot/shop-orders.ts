import { avaLowest } from './listing-floor';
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
 *
 * The seller's lowest price (listing-floor.ts, owner-approved 21 Dec 2026): an offer at or above it is agreed by Ava
 * there and then, with the very deal the seller's ACCEPT makes; lower ones go to the seller. With no lowest price set,
 * every offer goes to the seller. The seller answers in this chat or in the app (answerOffer, the app's Approvals).
 */
type Row = Record<string, any>;
export const OFFER_TTL_SEC = 48 * 3600;
export const OFFER_RULES = { perBuyerDay: 10, perSellerDay: 30, minShare: 0.3 } as const;

export type OrderRequest =
  | { kind: 'order'; n: number } | { kind: 'offer'; n: number; price: number | null }
  | { kind: 'answer'; verb: 'accept' | 'decline' | 'counter'; ref?: string; price?: number | null } | { kind: 'confirm'; yes: boolean };

export interface OrderDeps {
  store: { putRecord(id: string, item: Record<string, unknown>, ttlSec: number): Promise<void>; record(id: string): Promise<Row | null>; moveRecord(id: string, from: string, patch: Record<string, unknown>): Promise<boolean>;
    /** Creates only when absent (WaStore.putNew), so one offer message can never make two deals. */
    putNew?(id: string, item: Record<string, unknown>, ttlSec: number): Promise<boolean>;
    /** The seller's lists in the app (WaStore.addToSet): their open offers and the deals made in chat. */
    addToSet?(id: string, value: string, ttlSec: number): Promise<void> };
  /** The seller's lowest price for an item (listing-floor.ts). Absent or null: the offer goes to the seller. */
  floor?(listingId: string): Promise<number | null>;
  /** Whether the shop lets buyers bargain (Ava settings). Off, or unreadable: Ava agrees nothing herself. Absent: on. */
  bargain?(storefrontId: string): Promise<boolean>;
  /** The biggest discount the seller lets Ava give, in % (Ava settings). Absent or unreadable: only the lowest price counts. */
  maxDiscount?(storefrontId: string): Promise<number | null>;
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
const REF_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
/** The day in Lagos, for the seller's day lists. */
export const lagosDay = (ms: number) => new Date(ms + 3_600_000).toISOString().slice(0, 10);
export const offersKey = (sellerId: string, day: string) => `WAOFFERS#${sellerId}#${day}`;
export const dealsKey = (sellerId: string, day: string) => `WADEALS#${sellerId}#${day}`;
export const DEALS_LIST_TTL_SEC = 30 * 86_400;
/** Keeps a deal made in chat on the seller's list of WhatsApp orders. Never stops the sale. */
export async function rememberDeal(d: Pick<OrderDeps, 'store'>, sellerId: string, dealId: string, now: number) {
  await d.store.addToSet?.(dealsKey(sellerId, lagosDay(now)), dealId, DEALS_LIST_TTL_SEC).catch(() => undefined);
}
const MONEY = (n: number) => '₦' + Math.round(n).toLocaleString('en-NG');
const uuidFrom = (s: string) => { const h = createHash('sha256').update(s).digest('hex'); return `${h.slice(0, 8)}-${h.slice(8, 12)}-4${h.slice(13, 16)}-a${h.slice(17, 20)}-${h.slice(20, 32)}`; };
const newRef = () => Array.from({ length: 6 }, () => REF_ALPHABET[randomInt(0, 32)]).join('');
/** The same buyer offering the same price for the same item on the same day is the same offer: one ref, one deal. */
const autoRef = (buyerId: string, listingId: string, price: number, now: number) => {
  const h = createHash('sha256').update(`wa-offer:${buyerId}:${listingId}:${price}:${lagosDay(now)}`).digest();
  return Array.from({ length: 6 }, (_, i) => REF_ALPHABET[h[i] % 32]).join('');
};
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
        await rememberDeal(d, l!.ownerId, made.id, now);
        return { text: [`*Order started: ${String(l!.title).slice(0, 60)}*`, `${MONEY(price)} · deal *${deal?.shortCode ?? ''}*`,
          'Your money is held safely until you have the item.', '', 'Next: pay. Reply *MENU* → *My deals* → this deal → *Pay now*, or open:',
          new URL(`/agreements/details/${made.id}?action=pay`, d.webBase).href].join('\n'), session: { step: 'menu', dealId: made.id }, dealId: made.id };
      } catch (e) { return { text: `${refusal(e, 'The order didn’t go through.')} Nothing was paid.`, session: keep }; }
    }
    if (r.price == null) return { text: 'Send your price in naira, like *OFFER 1 15000*.', session: keep };
    if (r.price >= price) return { text: `That is not below the price (${MONEY(price)}). Send *ORDER ${r.n}* to buy at that price.`, session: keep };
    if (r.price < Math.max(RULES.orders.listingMinPrice, price * OFFER_RULES.minShare)) return { text: `That offer is too low for this item. Try a price closer to ${MONEY(price)}.`, session: keep };
    // At or above the seller's lowest price, Ava agrees it herself (one deal per buyer, item, price and day).
    const sellerFloor = d.floor ? await d.floor(l!.id).catch(() => null) : null;
    const pct = sellerFloor != null && d.maxDiscount ? await d.maxDiscount(String(l!.storefrontId)).catch(() => null) : null;
    const floor = avaLowest(sellerFloor, price, pct);
    const auto = floor != null && r.price >= floor && (d.bargain ? await d.bargain(String(l!.storefrontId)).catch(() => false) : true);
    const ref = auto ? autoRef(userId, l!.id, r.price, now) : newRef();
    const offer = { ref, buyerId: userId, sellerId: l!.ownerId, listingId: l!.id, title: String(l!.title).slice(0, 80), price: r.price, listPrice: price,
      ...(auto ? { floor, auto: true } : {}), status: 'OPEN', at: new Date(now).toISOString() };
    if (auto) {
      const had = await d.store.record(`WAOFFER#${ref}`);
      if (had) return sameOffer(had);
    }
    if (!(await d.limit('waOfferBuyer', userId, OFFER_RULES.perBuyerDay, 86_400)) || !(await d.limit('waOfferSeller', l!.ownerId, OFFER_RULES.perSellerDay, 86_400))) {
      return { text: 'Too many offers today. Try again tomorrow, or *ORDER* at the shown price.', session: keep };
    }
    if (auto && d.store.putNew) {
      if (!(await d.store.putNew(`WAOFFER#${ref}`, offer, OFFER_TTL_SEC))) return sameOffer(await d.store.record(`WAOFFER#${ref}`));
    } else await d.store.putRecord(`WAOFFER#${ref}`, offer, OFFER_TTL_SEC);
    if (auto) {
      const agreed = await agree(offer, r.price, 'OPEN', d, 'ava');
      if (agreed.dealId) return agreed;
      // The deal couldn't be made (the seller has no bank account yet, say): the offer goes to the seller instead.
    }
    return toSeller(offer, l!, price, userId, d, now);
  }

  if (r.kind === 'confirm') {
    const pending = session?.draft as { ref?: string; verb?: string; price?: number; at?: number } | undefined;
    if (!r.yes || !pending?.ref || !(now - Number(pending.at) < 10 * 60_000)) return { text: r.yes ? 'That question has timed out. Send your answer again.' : 'OK, nothing was sent.', session: null };
    const o = await d.store.record(`WAOFFER#${pending.ref}`);
    if (!o || o.sellerId !== userId || o.status !== 'OPEN') return { text: 'That offer is no longer open.', session: null };
    if (pending.verb === 'counter' && typeof pending.price === 'number') return counter(o, pending.price, d);
    return agree(o, o.price, 'OPEN', d, 'seller');
  }

  // ACCEPT / DECLINE / COUNTER: the named offer, or the latest one waiting on this person.
  const ref = r.ref ?? (await d.store.record(`WAOFFERLAST#${userId}`))?.ref;
  const o = typeof ref === 'string' && REF.test(ref) ? await d.store.record(`WAOFFER#${ref}`) : null;
  const sellerTurn = o?.status === 'OPEN' && o.sellerId === userId, buyerTurn = o?.status === 'COUNTERED' && o.buyerId === userId;
  if (!o || !(sellerTurn || buyerTurn)) return { text: 'There is no offer waiting for your answer.', session: keep };
  if (r.verb === 'decline') return { ...(await decline(o, sellerTurn, d)), session: keep };
  if (buyerTurn) {
    if (r.verb === 'counter') return { text: 'Reply *ACCEPT* to take the seller’s price, or *DECLINE*.', session: keep };
    return agree(o, o.counter, 'COUNTERED', d, 'buyer');
  }
  if (r.verb === 'counter') {
    if (!counterOk(o, r.price)) return { text: `Send your price above the buyer’s ${MONEY(o.price)}, like *COUNTER ${counterHint(o)}*.`, session: keep };
    return { text: `*Send a counter-offer of ${MONEY(r.price)}* for ${o.title}? If the buyer accepts, a deal is made at that price in your name.\n\nReply *YES* to send it, or *NO*.`,
      session: { step: 'ord_confirm', draft: { ref: o.ref, verb: 'counter', price: r.price, at: now } } };
  }
  return { text: `*Accept ${MONEY(o.price)}* for ${o.title}? A deal is made at that price in your name for the buyer to pay, paid into your saved bank account.\n\nReply *YES* to accept, or *NO*.`,
    session: { step: 'ord_confirm', draft: { ref: o.ref, verb: 'accept', at: now } } };
}

const counterOk = (o: Row, price: number | null | undefined): price is number => typeof price === 'number' && price > o.price && price >= RULES.orders.listingMinPrice;
const counterHint = (o: Row) => Math.round(Math.min(o.listPrice, o.price * 1.1));

async function decline(o: Row, sellerTurn: boolean, d: OrderDeps) {
  if (!(await d.store.moveRecord(`WAOFFER#${o.ref}`, o.status, { status: 'DECLINED' }))) return { text: 'That offer is no longer open.', ok: false };
  await d.notify(sellerTurn ? o.buyerId : o.sellerId, `Offer declined: ${o.title}`, sellerTurn ? `The seller declined your ${MONEY(o.price)} offer. You can still order at the shop’s price.` : `The buyer declined your ${MONEY(o.counter)} counter-offer.`);
  return { text: 'Offer declined. I’ve told them.', ok: true };
}

async function counter(o: Row, price: number, d: OrderDeps): Promise<Out> {
  if (!(await d.store.moveRecord(`WAOFFER#${o.ref}`, 'OPEN', { status: 'COUNTERED', counter: price }))) return { text: 'That offer is no longer open.', session: null };
  await d.store.putRecord(`WAOFFERLAST#${o.buyerId}`, { ref: o.ref }, OFFER_TTL_SEC);
  await d.notify(o.buyerId, `Counter-offer: ${MONEY(price)} for ${o.title}`, `The seller can do ${MONEY(price)} (you offered ${MONEY(o.price)}). Reply ACCEPT or DECLINE in the Cleer WhatsApp chat. Offer ${o.ref}.`);
  return { text: `*Counter-offer sent: ${MONEY(price)}.* If the buyer accepts, the deal is made at that price for them to pay.`, session: null };
}

/** An offer below the seller's lowest price (or with none set): the seller is told and answers ACCEPT, COUNTER or DECLINE. */
async function toSeller(offer: Row, l: Row, price: number, userId: string, d: OrderDeps, now: number): Promise<Out> {
  await d.store.putRecord(`WAOFFERLAST#${l.ownerId}`, { ref: offer.ref }, OFFER_TTL_SEC);
  await d.store.addToSet?.(offersKey(l.ownerId, lagosDay(now)), offer.ref, OFFER_TTL_SEC + 86_400).catch(() => undefined);
  const buyer = (await d.firstName(userId).catch(() => '')) || 'A buyer';
  await d.notify(l.ownerId, `Offer: ${MONEY(offer.price)} for ${String(l.title).slice(0, 40)}`,
    `${buyer} offered ${MONEY(offer.price)} (your price ${MONEY(price)}). Reply ACCEPT, COUNTER <price> or DECLINE in the Cleer WhatsApp chat. Offer ${offer.ref}, open 48 hours.`);
  return { text: `*Offer sent: ${MONEY(offer.price)} for ${String(l.title).slice(0, 60)}*\nI’ll tell you here when the seller answers (offer ${offer.ref}, open 48 hours). Nothing is paid until you agree a deal and pay it.`, session: null };
}

/** The same offer sent again: never a second deal. */
function sameOffer(o: Row | null): Out {
  if (o?.status === 'ACCEPTED') return { text: o.shortCode ? `✅ *Your offer of ${MONEY(o.price)} is already agreed.* Deal *${o.shortCode}* is waiting for you: pay it from *MENU* → *My deals*.`
    : `✅ *Your offer of ${MONEY(o?.price ?? 0)} is already agreed.* The deal will show in *MENU* → *My deals* in a moment.`, session: null, ...(o.dealId ? { dealId: o.dealId } : {}) };
  if (o?.status === 'OPEN') return { text: `*Your offer of ${MONEY(o.price)} is with the seller* (offer ${o.ref}). I’ll tell you here when they answer.`, session: null };
  return { text: 'You already made that offer today. Send *ORDER* to buy at the shown price, or offer a different price.', session: null };
}

/**
 * The seller's answer from the app's Approvals (prototype v2 ws7): the same as ACCEPT / COUNTER <price> / DECLINE and
 * YES in this chat, without the YES (the app asks first). Only the seller of an offer still waiting on them.
 */
export async function answerOffer(sellerId: string, ref: string, verb: 'accept' | 'counter' | 'decline', price: number | null | undefined, d: OrderDeps) {
  const o = REF.test(ref) ? await d.store.record(`WAOFFER#${ref}`) : null;
  if (!o || o.sellerId !== sellerId || o.status !== 'OPEN') return { ok: false, code: 'NOT_OPEN', text: 'That offer is no longer open.' };
  if (verb === 'decline') { const r = await decline(o, true, d); return { ok: r.ok, code: r.ok ? 'DECLINED' : 'NOT_OPEN', text: r.text }; }
  if (verb === 'counter') {
    if (!counterOk(o, price)) return { ok: false, code: 'BAD_PRICE', text: `Send your price above the buyer’s ${MONEY(o.price)}, like ${MONEY(counterHint(o))}.` };
    const r = await counter(o, price, d);
    return { ok: r.text.startsWith('*Counter'), code: r.text.startsWith('*Counter') ? 'COUNTERED' : 'NOT_OPEN', text: r.text };
  }
  const r = await agree(o, o.price, 'OPEN', d, 'seller');
  return { ok: !!r.dealId, code: r.dealId ? 'ACCEPTED' : 'NOT_MADE', text: r.text, ...(r.dealId ? { dealId: r.dealId } : {}) };
}

/** The agreed price becomes a deal, made once: the offer is moved first, so two answers can't make two deals. */
/** who 'ava': the offer met the seller's lowest price, so Ava agreed it for them (the reply goes to the buyer). */
async function agree(o: Row, amount: number, from: string, d: OrderDeps, who: 'seller' | 'buyer' | 'ava'): Promise<Out> {
  const now = (d.now ?? Date.now)();
  if (!(await d.store.moveRecord(`WAOFFER#${o.ref}`, from, { status: 'ACCEPTED' }))) {
    return who === 'ava' ? sameOffer(await d.store.record(`WAOFFER#${o.ref}`)) : { text: 'That offer is no longer open.', session: null };
  }
  let made: { id: string; shortCode: string };
  try { made = await d.createAsSeller(o.sellerId, { buyerId: o.buyerId, item: o.title, amount }); }
  catch (e) {
    await d.store.moveRecord(`WAOFFER#${o.ref}`, 'ACCEPTED', { status: from });
    return { text: `${refusal(e, 'The deal couldn’t be made just now.')} The offer is still open: try again in a minute.`, session: null };
  }
  // The offer remembers its deal (a repeat of the same offer is pointed to it), and the deal joins the seller's chat orders.
  await d.store.moveRecord(`WAOFFER#${o.ref}`, 'ACCEPTED', { dealId: made.id, shortCode: made.shortCode }).catch(() => false);
  await rememberDeal(d, o.sellerId, made.id, now);
  if (who === 'ava') {
    await d.notify(o.sellerId, `Ava agreed ${MONEY(amount)} for ${String(o.title).slice(0, 40)}`,
      `A buyer offered ${MONEY(amount)} (your price ${MONEY(o.listPrice)}, your lowest ${MONEY(o.floor)}), so Ava agreed it for you. Deal ${made.shortCode} waits for their payment. Don’t send the item before they pay.`);
    return { text: `✅ *The seller’s shop agreed ${MONEY(amount)}* for ${String(o.title).slice(0, 60)}.\nDeal *${made.shortCode}* is ready for you to accept and pay: *MENU* → *My deals*. Your money is held safely until you have the item.`, session: null, dealId: made.id };
  }
  await d.notify(who === 'seller' ? o.buyerId : o.sellerId, `Offer agreed: ${MONEY(amount)} for ${o.title}`,
    who === 'seller' ? `The seller accepted. Deal ${made.shortCode} is ready for you to accept and pay; your money is held safely until you have the item.`
      : `The buyer accepted your price. Deal ${made.shortCode} waits for their payment. Don’t send the item before they pay.`);
  return { text: who === 'seller' ? `✅ *Deal ${made.shortCode} made at ${MONEY(amount)}.* The buyer has been told to pay. Don’t send the item before they pay.`
    : `✅ *Deal ${made.shortCode} made at ${MONEY(amount)}.* Pay it from *MENU* → *My deals*; your money is held safely until you have the item.`, session: null, dealId: made.id };
}
