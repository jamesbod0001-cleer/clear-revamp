import { createHash } from 'node:crypto';
import { answerOffer, dealsKey, lagosDay, offersKey, OFFER_TTL_SEC, type OrderDeps } from './shop-orders';
import type { WaStore } from './store';
import { redactForSeller } from './seller-safe';

/**
 * The seller's WhatsApp desk in the app (prototype v2 ws7–ws10): price offers waiting for them, the buyer chats Ava is
 * having about their shop (and taking one over), and the paid orders that came from WhatsApp. The app reaches it
 * through growth-action (waSellerDesk), which asks the WhatsApp assistant as the signed-in seller: every list here is
 * read for that seller only, from records written under their own id.
 *
 * Buyer chats are kept short and briefly: the last 40 lines of each, for 3 days (a reply is only possible within
 * WhatsApp's 24 hours anyway). Buyers are shown by first name and an initial, never by number.
 *   WACHATS#<sellerId>#<day>       → the chats of a seller's day (Lagos)
 *   WACHAT#<sellerId>#<threadId>   → one chat: the buyer's masked name and its lines
 *   WATAKE#<threadId>              → the seller answering this chat themselves: Ava stays quiet in it. It lapses
 *                                    TAKE_TTL_SEC after the seller's last message, and the buyer can leave it (END).
 *
 * The seller never sees a code, PIN, bank account or card number from the buyer (seller-safe.ts): such lines are kept
 * with that part hidden, and in a chat the seller took over, a message carrying one isn't passed on at all.
 */
type Row = Record<string, any>;
export type DeskStore = Pick<WaStore, 'record' | 'putRecord' | 'addToSet' | 'setMembers' | 'deleteRecord'>;
export type ChatLine = { who: 'buyer' | 'ava' | 'seller'; text: string; at: string };

export const CHAT_TTL_SEC = 3 * 86_400;
/** Long enough for a conversation; a seller who goes quiet hands the chat back to Ava on their own. */
export const TAKE_TTL_SEC = 2 * 3600;
const CHAT_LINES = 40;
const LINE_MAX = 300;
const DAY_MS = 86_400_000;
export const chatsKey = (sellerId: string, day: string) => `WACHATS#${sellerId}#${day}`;
export const chatKey = (sellerId: string, threadId: string) => `WACHAT#${sellerId}#${threadId}`;
export const takeKey = (threadId: string) => `WATAKE#${threadId}`;
const THREAD = /^wa_[a-f0-9]{64}$/;
/** Same as assistant.ts ASSISTANT_ACTOR (not imported: assistant.ts imports this file). */
const ASSISTANT_ACTOR_DESK = 'system:whatsapp-assistant';
const ID = /^[A-Za-z0-9-]{1,100}$/;
function fail(code: string, message: string): never { throw new Error(`${code}|${message}`); }
const clean = (s: unknown, max = LINE_MAX) => String(s ?? '').replace(/[\u0000-\u0008\u000b-\u001f\u007f\u202a-\u202e\u2066-\u2069]/g, '').trim().slice(0, max);
const days = (now: number, n: number) => Array.from({ length: n }, (_, i) => lagosDay(now - i * DAY_MS));

/** "Tunde Adebayo" → "Tunde A.": a buyer as the app shows one elsewhere. Never a number. */
export function maskedBuyer(name: string | null | undefined, last?: string | null) {
  const parts = String(name ?? '').normalize('NFKC').replace(/[^\p{L}\s'-]/gu, ' ').trim().split(/\s+/).filter(Boolean);
  const first = (parts[0] ?? '').slice(0, 30);
  const initial = (last ?? parts[1] ?? '').trim().slice(0, 1).toUpperCase();
  if (!first) return 'WhatsApp buyer';
  return `${first[0].toUpperCase()}${first.slice(1)}${initial ? ` ${initial}.` : ''}`;
}

/** Adds lines to a seller's chat with one buyer, and puts the chat on today's list. Best effort: never stops a reply. */
export async function noteShopChat(store: DeskStore, sellerId: string, threadId: string, buyer: string, lines: ChatLine[], now: number) {
  if (!ID.test(sellerId) || !THREAD.test(threadId) || !lines.length) return;
  const row = await store.record(chatKey(sellerId, threadId));
  const messages = [...(Array.isArray(row?.messages) ? row!.messages : []),
    ...lines.map(l => ({ ...l, text: clean(l.who === 'seller' ? l.text : redactForSeller(l.text)) })).filter(l => l.text)].slice(-CHAT_LINES);
  await store.putRecord(chatKey(sellerId, threadId), { sellerId, threadId, buyer: row?.buyer ?? buyer, messages, updatedAt: new Date(now).toISOString() }, CHAT_TTL_SEC);
  await store.addToSet(chatsKey(sellerId, lagosDay(now)), threadId, CHAT_TTL_SEC);
}

/** Who has taken this chat over, if anyone: Ava stays quiet in it until they hand it back. */
export async function takenBy(store: Pick<WaStore, 'record'>, threadId: string): Promise<{ sellerId: string; handle: string } | null> {
  if (!THREAD.test(threadId)) return null;
  const row = await store.record(takeKey(threadId));
  return typeof row?.sellerId === 'string' ? { sellerId: row.sellerId, handle: String(row.handle ?? '') } : null;
}

/** The buyer left the seller's chat (END): Ava answers them again. Only the seller who has it is taken off. */
export async function endTake(store: Pick<WaStore, 'record' | 'deleteRecord'>, threadId: string, sellerId: string) {
  if ((await takenBy(store, threadId))?.sellerId === sellerId) await store.deleteRecord(takeKey(threadId));
}

export interface DeskDeps {
  store: DeskStore;
  /** Offers are answered with the chat's own rules (shop-orders.ts). */
  orders: OrderDeps;
  /** Sends a message into a buyer's WhatsApp chat (WhatsAppSupportStore.reply). Throws if WhatsApp's 24 hours are over. */
  reply(input: { threadId: string; requestId: string; text: string; actor: string; name: string; resolve: boolean }): Promise<unknown>;
  /** The seller's shop: its name and handle, or null with no shop. */
  shop(sellerId: string): Promise<{ name: string; handle: string } | null>;
  /** A Cleer customer as a buyer is shown: first name and an initial. */
  buyerLabel(userId: string): Promise<string>;
  deal(id: string): Promise<Row | null>;
  shipment(id: string): Promise<Row | null>;
  limit(name: string, subject: string, max: number, windowSec: number): Promise<boolean>;
  now?: () => number;
}

const PAID = new Set(['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'RELEASED', 'DISPUTED']);
export type DeskOp = 'offers' | 'answerOffer' | 'chats' | 'chat' | 'takeOver' | 'handBack' | 'send' | 'orders';

export async function sellerDesk(op: string, sellerId: string, p: Row, d: DeskDeps): Promise<unknown> {
  if (!ID.test(sellerId)) fail('FORBIDDEN', 'Sign in again.');
  const now = (d.now ?? Date.now)();
  switch (op as DeskOp) {
    case 'offers': {
      const refs = [...new Set((await Promise.all(days(now, 3).map(day => d.store.setMembers(offersKey(sellerId, day))))).flat())].slice(0, 60);
      const rows = (await Promise.all(refs.map(ref => d.store.record(`WAOFFER#${ref}`)))).filter((o): o is Row => !!o && o.sellerId === sellerId && o.status === 'OPEN');
      const offers = await Promise.all(rows.map(async o => ({
        ref: o.ref, title: clean(o.title, 80), price: o.price, listPrice: o.listPrice,
        floor: d.orders.floor ? await d.orders.floor(o.listingId).catch(() => null) : null,
        buyer: await d.buyerLabel(o.buyerId).catch(() => 'A buyer'), at: o.at,
        expiresAt: new Date(Date.parse(o.at) + OFFER_TTL_SEC * 1000).toISOString(),
      })));
      return { offers: offers.sort((a, b) => String(b.at).localeCompare(String(a.at))).slice(0, 30) };
    }
    case 'answerOffer': {
      const verb = p.verb;
      if (verb !== 'accept' && verb !== 'counter' && verb !== 'decline') fail('BAD_REQUEST', 'Choose Accept, Counter or Decline.');
      if (!(await d.limit('waDeskOffer', sellerId, 60, 3600))) fail('TOO_MANY', 'Too many answers just now. Try again in a few minutes.');
      const price = p.price == null ? null : Number(p.price);
      return answerOffer(sellerId, String(p.ref ?? ''), verb, Number.isFinite(price) ? price : null, d.orders);
    }
    case 'chats': {
      const ids = [...new Set((await Promise.all(days(now, 3).map(day => d.store.setMembers(chatsKey(sellerId, day))))).flat())].filter(t => THREAD.test(t)).slice(0, 60);
      const rows = (await Promise.all(ids.map(t => d.store.record(chatKey(sellerId, t))))).filter((c): c is Row => !!c && c.sellerId === sellerId);
      const chats = await Promise.all(rows.map(async c => {
        const last = Array.isArray(c.messages) ? c.messages[c.messages.length - 1] : null;
        const take = await takenBy(d.store, c.threadId);
        return { threadId: c.threadId, buyer: c.buyer, last: clean(last?.text, 80), lastWho: last?.who ?? null, at: c.updatedAt, mine: take?.sellerId === sellerId };
      }));
      return { chats: chats.sort((a, b) => String(b.at).localeCompare(String(a.at))).slice(0, 30) };
    }
    case 'chat': {
      const c = await ownChat(d, sellerId, p.threadId);
      const take = await takenBy(d.store, c.threadId);
      return { threadId: c.threadId, buyer: c.buyer, messages: Array.isArray(c.messages) ? c.messages : [], mine: take?.sellerId === sellerId, at: c.updatedAt };
    }
    case 'takeOver': {
      const c = await ownChat(d, sellerId, p.threadId);
      const take = await takenBy(d.store, c.threadId);
      if (take && take.sellerId !== sellerId) fail('TAKEN', 'Another shop is answering this buyer right now.');
      const shop = await d.shop(sellerId);
      if (!shop) fail('NO_SHOP', 'Open your shop first.');
      await d.store.putRecord(takeKey(c.threadId), { sellerId, handle: shop!.handle, at: new Date(now).toISOString() }, TAKE_TTL_SEC);
      // The buyer is told who they are talking to now, what never to send, and how to leave. Only once per takeover, and
      // only while WhatsApp allows a reply; the shop's chat still works without it.
      if (!take) {
        const name = clean(shop!.name, 40) || shop!.handle;
        await d.reply({ threadId: c.threadId, requestId: createHash('sha256').update(`take:${sellerId}:${c.threadId}:${now}`).digest('hex').slice(0, 32),
          text: [`*${name} is answering you here.*`, 'What you send now goes to the shop. Never send a PIN, a code, or bank or card details to a shop: Cleer never needs them in chat.',
            'Send *END* at any time to go back to Cleer.'].join('\n'),
          actor: ASSISTANT_ACTOR_DESK, name: 'Cleer assistant', resolve: false }).catch(() => undefined);
      }
      return { ok: true, mine: true };
    }
    case 'handBack': {
      const c = await ownChat(d, sellerId, p.threadId);
      const take = await takenBy(d.store, c.threadId);
      if (take?.sellerId === sellerId) await d.store.deleteRecord(takeKey(c.threadId));
      return { ok: true, mine: false };
    }
    case 'send': {
      const c = await ownChat(d, sellerId, p.threadId);
      const text = clean(p.text, 1000);
      if (!text) fail('EMPTY', 'Type a message first.');
      if (!/^[A-Za-z0-9-]{8,64}$/.test(String(p.requestId ?? ''))) fail('BAD_REQUEST', 'Try again.');
      if ((await takenBy(d.store, c.threadId))?.sellerId !== sellerId) fail('NOT_TAKEN', 'Take over the chat first, so Ava stops answering.');
      if (!(await d.limit('waDeskSend', sellerId, 60, 3600))) fail('TOO_MANY', 'Too many messages just now. Try again in a few minutes.');
      const shop = await d.shop(sellerId);
      if (!shop) fail('NO_SHOP', 'Open your shop first.');
      const requestId = createHash('sha256').update(`desk:${sellerId}:${c.threadId}:${p.requestId}`).digest('hex').slice(0, 32);
      try {
        await d.reply({ threadId: c.threadId, requestId, text: `*${clean(shop!.name, 40) || shop!.handle}:* ${text}`, actor: `system:shop-seller:${sellerId}`, name: clean(shop!.name, 40) || shop!.handle, resolve: false });
      } catch (e: any) {
        const m = String(e?.message ?? '');
        if (/reply window has closed/i.test(m)) fail('WINDOW_CLOSED', 'This buyer last wrote more than 24 hours ago. WhatsApp lets you reply once they write again.');
        if (/already accepted/i.test(m)) return { ok: true };
        fail('NOT_SENT', 'That message didn’t go. Check your connection and try again.');
      }
      await noteShopChat(d.store, sellerId, c.threadId, c.buyer, [{ who: 'seller', text, at: new Date(now).toISOString() }], now);
      // The takeover lapses TAKE_TTL_SEC after the seller's last message, not their first.
      await d.store.putRecord(takeKey(c.threadId), { sellerId, handle: shop!.handle, at: new Date(now).toISOString() }, TAKE_TTL_SEC);
      return { ok: true };
    }
    case 'orders': {
      const ids = [...new Set((await Promise.all(days(now, 14).map(day => d.store.setMembers(dealsKey(sellerId, day))))).flat())].filter(i => ID.test(i)).slice(0, 80);
      const deals = (await Promise.all(ids.map(id => d.deal(id).catch(() => null)))).filter((a): a is Row => !!a && a.recipientId === sellerId && PAID.has(a.status));
      const orders = await Promise.all(deals.map(async a => {
        const s = a.activeShipmentId ? await d.shipment(a.activeShipmentId).catch(() => null) : null;
        return { id: a.id, shortCode: a.shortCode, item: clean(a.description, 80), amount: a.amount, status: a.status,
          buyer: a.senderId ? await d.buyerLabel(a.senderId).catch(() => 'A buyer') : 'A buyer',
          delivery: s && s.agreementId === a.id && s.sellerId === sellerId ? String(s.status ?? '') : null, at: a.createdAt };
      }));
      return { orders: orders.sort((a, b) => String(b.at).localeCompare(String(a.at))).slice(0, 40) };
    }
    default: return fail('UNKNOWN_ACTION', 'Not available.');
  }
}

async function ownChat(d: DeskDeps, sellerId: string, threadId: unknown): Promise<Row> {
  const id = String(threadId ?? '');
  const c = THREAD.test(id) ? await d.store.record(chatKey(sellerId, id)) : null;
  if (!c || c.sellerId !== sellerId) fail('NOT_FOUND', 'This chat has ended or isn’t yours.');
  return c!;
}
