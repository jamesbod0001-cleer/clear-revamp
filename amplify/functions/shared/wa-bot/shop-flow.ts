import type { WhatsAppInteractive } from '../termii-whatsapp';
import { RULES } from '../rules';
import { naira } from './deals';
import { sellerPromiseLines } from './seller-promise';

/**
 * Opening a shop, and adding products to it, inside the Cleer chat (prototype v2, chat 12 "Seller · open a shop in
 * the chat"; chat 15 "Add product"). Every step goes through the app's own shop function as the seller
 * (storefront-action create / upsertListing / setStatus), so the same rules apply as in the app: who may open a shop,
 * the shop link, the new-seller price cap, the minimum price.
 *
 * Differences from the prototype, both recorded in claude/prototype-differences: the product has no photo (the chat
 * provider does not pass photos to Cleer; one can be added in the app), and there is no "lowest price" yet (nowhere
 * to keep it until offers are built).
 */
export type ShopItem = { title: string; price: number; stock: number | null };
export type ShopInfo = { handle: string; name: string; status: string };
export interface ShopDeps {
  /** The seller's own shop, or null. */
  mine(userId: string): Promise<ShopInfo | null>;
  create(userId: string, name: string, handle: string): Promise<void>;
  addItem(userId: string, item: ShopItem): Promise<void>;
  /** Puts the shop live. Refused with the app's own reason when something is missing (ID, payout bank). */
  open(userId: string): Promise<void>;
  /** Where the shop is: the shop page, and a WhatsApp link that opens a chat with Cleer about this shop. */
  links(handle: string, name: string): { page: string; chat: string | null };
}
export type ShopReply = { text: string; interactive?: WhatsAppInteractive };
export type ShopResult = { replies: ShopReply[]; next: { step: string; draft: Record<string, unknown> } | null };

const FOOTER = RULES.whatsapp.footer;
export const ITEM_EXAMPLE = 'White sneakers 25000 x3';
const ASK_ITEM = `Send your first product with its name, price and how many you have.\nExample: *${ITEM_EXAMPLE}*`;
const ASK_NEXT = `Send the next product the same way.\nExample: *${ITEM_EXAMPLE}*`;
const RESERVED = new Set(['admin', 'cleer', 'support', 'help', 'api', 'app', 'www', 'pay', 'store', 'login']);

/** Words that start opening a shop. SHOP alone is the menu of a shop that exists. */
export const OPEN_SHOP = /^(open (a |my )?shop|start (a |my )?shop|create (a |my )?shop|i (want to|wan) open (a )?shop)[.! ]*$/i;
export const ADD_PRODUCT = /^(add (a )?(new )?(product|item)|new (product|item))[.! ]*$/i;

/** A price as people type it: 25000, ₦25,000, 25k, 1.5m. The shop's own minimum is checked by the caller. */
function priceOf(text: string): number | null {
  const m = /^₦?\s*(?:ngn|n)?\s*([\d][\d,. ]*)\s*(k|m|thousand|million)?\s*(?:naira)?$/i.exec(text.trim());
  if (!m) return null;
  const unit: Record<string, number> = { k: 1e3, thousand: 1e3, m: 1e6, million: 1e6 };
  const v = Number(m[1].replace(/[, ]/g, '')) * (m[2] ? unit[m[2].toLowerCase()] : 1);
  return Number.isFinite(v) && v > 0 && v <= 1e9 ? Math.round(v * 100) / 100 : null;
}

/** "White sneakers 25000 x3", "Canvas bag ₦17k 5 pcs", "Wig 45000" (number left not counted). */
export function parseItem(text: string): ShopItem | null {
  const t = text.normalize('NFKC').replace(/\s+/g, ' ').trim().replace(/[.!]+$/, '');
  if (t.length < 4 || t.length > 120) return null;
  const m = /^(.+?)\s+(₦?\s*(?:ngn|n)?\s*\d[\d,.]*\s*(?:k|m|thousand|million)?(?:\s*naira)?)(?:\s*(?:[x×*]\s*(\d{1,5})|(\d{1,5})\s*(?:pcs|pieces|piece|left|in stock|units?|qty)))?$/i.exec(t);
  if (!m) return null;
  const title = m[1].replace(/[,:;-]+$/, '').trim();
  const price = priceOf(m[2]);
  const n = m[3] ?? m[4];
  if (!/\p{L}/u.test(title) || title.length > 80 || price == null) return null;
  return { title, price, stock: n == null ? null : Number(n) };
}

/** A shop link from the shop's name: "Tunde’s Kicks" → "tundes-kicks". */
export function handleFor(name: string, attempt = 0): string {
  let h = name.normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/['’`]/g, '')
    .replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 20).replace(/-+$/, '');
  if (h.length < 3) h = `${h || 'shop'}-shop`.slice(0, 20);
  if (RESERVED.has(h)) h = `${h}-shop`;
  return attempt ? `${h}-${attempt + 1}` : h;
}

/** The app's refusal ("CODE|message") as words, with the chat's own way to fix the usual gaps. */
function why(e: unknown): string {
  const raw = String((e as any)?.message ?? '');
  const m = /^([A-Z_]+)\|([\s\S]{1,400})$/.exec(raw);
  if (!m) return 'That didn’t go through. Try again in a minute, or reply *AGENT*.';
  const said = m[2] === m[1] ? 'That didn’t go through.' : m[2];
  const fixes = [/nin|identity|verify/i.test(said) ? 'Send *ID* to confirm who you are.' : '', /bank|payout/i.test(said) ? 'Send *BANK* to add the account you are paid into.' : ''].filter(Boolean);
  return [m[1] === 'NOT_ELIGIBLE' ? `*Before your shop can open:*\n${said.split(' · ').map(x => `• ${x}`).join('\n')}` : said, ...fixes].join('\n');
}
const itemLine = (i: ShopItem) => `${i.title} · ${naira(i.price)} · ${i.stock == null ? 'number left not counted' : i.stock === 0 ? 'sold out' : `${i.stock} in stock`}`;
const moreButtons = (body: string): ShopReply => {
  const interactive: WhatsAppInteractive = { kind: 'buttons', body, footer: FOOTER, options: [
    { id: 'wa_o_open', title: 'Open my shop' }, { id: 'wa_o_more', title: 'Add another' }] };
  return { text: body, interactive };
};

/** Shown when the shop is live: its links, and what to send next. */
export function shopOpened(shop: { handle: string; name: string }, d: ShopDeps, already = false): ShopReply[] {
  const l = d.links(shop.handle, shop.name);
  return [{ text: [already ? `*${shop.name} is open*` : `*Your shop is open* 🎉`,
    'Cleer answers buyers who message about your shop, day and night, and only shows what is in stock.', '',
    `Your shop: ${l.page}`, ...(l.chat ? [`Buyers chat with Cleer about it here: ${l.chat}`] : []), '',
    'To put it on your WhatsApp Status, forward the next message to *My status*.'].join('\n') },
  { text: [`🛍️ *${shop.name}* is on Cleer.`, 'Pay safely: your money is held until you get your order.', l.chat ?? l.page].join('\n') },
  { text: 'I’ll message you here when there is something for you to do. Send *SHOP* at any time for your shop menu.' }];
}

/** Start: "Open a shop". A seller who has a shop already gets its menu words instead. */
export async function shopStart(userId: string, d: ShopDeps): Promise<ShopResult> {
  const shop = await d.mine(userId);
  if (shop) return { replies: [{ text: `You already have a shop: *${shop.name}*.\nSend *ADD PRODUCT* to add an item, or *SHOP* for your shop menu.` }], next: null };
  return { replies: [{ text: ['*Open your shop*', ...sellerPromiseLines(), '', 'What is your shop called?'].join('\n') }], next: { step: 'o_name', draft: {} } };
}
/** "ADD PRODUCT" for a seller with a shop. */
export async function addStart(userId: string, d: ShopDeps): Promise<ShopResult> {
  const shop = await d.mine(userId);
  if (!shop) return { replies: [{ text: 'You don’t have a shop yet. Send *OPEN A SHOP* to open one here.' }], next: null };
  return { replies: [{ text: `*Add a product*\nSend its name, price and how many you have.\nExample: *${ITEM_EXAMPLE}*` }], next: { step: 'o_item', draft: { adding: true } } };
}

export async function shopStep(step: string, draft: Record<string, unknown>, text: string, choice: string | undefined, userId: string, d: ShopDeps): Promise<ShopResult> {
  const t = text.trim();
  const again = (replies: ShopReply[]): ShopResult => ({ replies, next: { step, draft } });
  if (/^(cancel|stop|exit)[.! ]*$/i.test(t) || choice === 'wa_o_cancel') return { replies: [{ text: 'Okay, stopped. Nothing else was changed. Send *SHOP* at any time.' }], next: null };
  if (step === 'o_name') {
    const name = t.normalize('NFKC').replace(/\s+/g, ' ');
    if (name.length < RULES.storefront.nameMin || name.length > RULES.storefront.nameMax || /\d{7,}|https?:|www\./i.test(name)) {
      return again([{ text: `Send a shop name of ${RULES.storefront.nameMin} to ${RULES.storefront.nameMax} letters, with no phone number or link.` }]);
    }
    for (let attempt = 0; attempt < 5; attempt++) {
      try { await d.create(userId, name, handleFor(name, attempt)); break; }
      catch (e: any) {
        if (/^HANDLE_TAKEN\|/.test(String(e?.message)) && attempt < 4) continue;
        if (/^EXISTS\|/.test(String(e?.message))) return { replies: [{ text: 'You already have a shop. Send *SHOP* for your shop menu.' }], next: null };
        return { replies: [{ text: why(e) }], next: /^INVALID_NAME\|/.test(String(e?.message)) ? { step, draft } : null };
      }
    }
    return { replies: [{ text: `*${name}* is set up.\n\n${ASK_ITEM}` }], next: { step: 'o_item', draft: { name } } };
  }
  if (step === 'o_item') {
    const item = parseItem(t);
    if (!item) return again([{ text: `I couldn’t read that. Send the name, then the price, then how many.\nExample: *${ITEM_EXAMPLE}*` }]);
    if (item.price < RULES.orders.listingMinPrice) return again([{ text: `The price must be at least ${naira(RULES.orders.listingMinPrice)}.` }]);
    try { await d.addItem(userId, item); }
    catch (e) { return again([{ text: why(e) }]); }
    const added = `*Added:* ${itemLine(item)}\nYou can add a photo later in the Cleer app.`;
    if (draft.adding) {
      const shop = await d.mine(userId);
      return { replies: [{ text: `${added}\n\nSend *ADD PRODUCT* for another, or *SHOP* for your shop menu.${shop && shop.status !== 'LIVE' ? '\nYour shop is not open yet: send *OPEN MY SHOP*.' : ''}` }], next: null };
    }
    return { replies: [moreButtons(`${added}\n\nAdd another product, or open your shop now?`)], next: { step: 'o_more', draft } };
  }
  if (step === 'o_more') {
    if (choice === 'wa_o_more' || /^(add another|another|add more)[.! ]*$/i.test(t)) return { replies: [{ text: ASK_NEXT }], next: { step: 'o_item', draft } };
    if (choice === 'wa_o_open' || /^(open( my shop)?|open it|done)[.! ]*$/i.test(t)) return openShop(userId, d);
    // A product typed straight away is taken as "add another".
    if (parseItem(t)) return shopStep('o_item', draft, text, undefined, userId, d);
    return again([moreButtons('Tap *Open my shop*, or *Add another* to add a product.')]);
  }
  return { replies: [{ text: 'Send *SHOP* for your shop menu.' }], next: null };
}

/** "OPEN MY SHOP" (or the button): live, with its links, or the app's reason it can't be yet. */
export async function openShop(userId: string, d: ShopDeps): Promise<ShopResult> {
  const shop = await d.mine(userId);
  if (!shop) return { replies: [{ text: 'You don’t have a shop yet. Send *OPEN A SHOP* to open one here.' }], next: null };
  if (shop.status === 'SUSPENDED') return { replies: [{ text: 'Cleer has paused your shop. Reply *AGENT* to talk to us.' }], next: null };
  if (shop.status === 'LIVE') return { replies: shopOpened(shop, d, true), next: null };
  try { await d.open(userId); }
  catch (e) { return { replies: [{ text: `${why(e)}\n\nYour shop and products are saved. Send *OPEN MY SHOP* when that’s done.` }], next: null }; }
  return { replies: shopOpened(shop, d), next: null };
}
