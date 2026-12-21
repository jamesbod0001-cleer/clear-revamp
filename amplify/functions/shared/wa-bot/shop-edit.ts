import { RULES } from '../rules';
import { moneyUpdate } from '../payment-settlement';
import { shopOrderCap, newSellerListingMessage } from '../shop-rules';
import { parseAmount } from './create-flow';
import type { WaSession } from './store';

/**
 * A seller changes a price or the number left by saying it in the Cleer chat (prototype v2, chat 15: "white sneakers
 * sold out", "canvas now 17000"). Nothing changes until the seller confirms: the bot names the one item it matched,
 * shows the old and new value, and waits for YES. The change then goes through the same guarded write the app's item
 * editor uses, so a sale or an edit in the app in between is never overwritten. The owner only: staff use the app.
 */
type Row = Record<string, any>;
/** add: `value` more items on top of the number left ("add 10 canvas"), not a new number left. */
export type ShopEdit = { item: string; field: 'price' | 'stock'; value: number; add?: boolean };
export type EditDraft = { listingId: string; field: 'price' | 'stock'; value: number; at: number };
/** How long a question "Change X?" stays answerable. After it, YES means nothing. */
export const EDIT_CONFIRM_MS = 10 * 60_000;
export const MAX_CHAT_STOCK = 100_000;
const AMOUNT = '(₦?\\s*(?:ngn|n)?\\s*\\d[\\d,. ]*\\s*(?:k|m|thousand|million)?(?:\\s*naira)?)';
const NAME = '([\\p{L}\\p{N}][\\p{L}\\p{N}\\s\'’&+./-]{1,58}?)';
const PRICE = [new RegExp(`^${NAME}\\s+(?:is\\s+|na\\s+)?now\\s+${AMOUNT}$`, 'iu'),
  new RegExp(`^(?:change|set|update)\\s+(?:the\\s+)?price\\s+(?:of|for)\\s+${NAME}\\s+to\\s+${AMOUNT}$`, 'iu')];
const SOLD_OUT = new RegExp(`^${NAME}\\s+(?:is\\s+|are\\s+|has\\s+|have\\s+)?(?:sold\\s+out|out\\s+of\\s+stock|finished|don\\s+finish)$`, 'iu');
const LEFT = [new RegExp(`^${NAME}\\s+(?:now\\s+)?(\\d{1,6})\\s+(?:left|remaining|in\\s+stock|remain)$`, 'iu'),
  new RegExp(`^${NAME}\\s+stock\\s+(?:is\\s+|now\\s+)?(\\d{1,6})$`, 'iu')];

/** The change a seller's message asks for, or null when it is not one of the plain-word forms. */
export function parseShopEdit(text: string): ShopEdit | null {
  const t = text.normalize('NFKC').trim().replace(/[.!]+$/, '').replace(/\s+/g, ' ');
  if (t.length < 5 || t.length > 120) return null;
  const more = new RegExp(`^add\\s+(\\d{1,5})\\s+(?:more\\s+)?${NAME}$`, 'iu').exec(t);
  if (more && Number(more[1]) > 0) return { item: more[2].trim(), field: 'stock', value: Number(more[1]), add: true };
  const sold = SOLD_OUT.exec(t);
  if (sold) return { item: sold[1].trim(), field: 'stock', value: 0 };
  for (const r of LEFT) { const m = r.exec(t); if (m) return { item: m[1].trim(), field: 'stock', value: Number(m[2]) }; }
  for (const r of PRICE) {
    const m = r.exec(t);
    const amount = m ? parseAmount(m[2]) : null;
    if (m && amount != null) return { item: m[1].trim(), field: 'price', value: amount };
  }
  return null;
}

const MONEY = (n: number) => '₦' + n.toLocaleString('en-NG', { maximumFractionDigits: 2 });
const words = (s: string) => s.normalize('NFKC').toLowerCase().replace(/[^\p{L}\p{N}\s]/gu, ' ').split(/\s+/).filter(Boolean);
const left = (n: unknown) => n == null ? 'not counted' : n === 0 ? 'sold out' : `${n} left`;
const unchanged = (field: string, value: string | number | null | undefined) => value == null
  ? { or: [{ [field]: { attributeExists: false } }, { [field]: { attributeType: '_null' } }] }
  : { [field]: { eq: value } };
const dropIsLive = (l: Row, now: number) => !!l.priceDropEndsAt && Date.parse(l.priceDropEndsAt) > now;

/** Why this item can't be changed from the chat, or '' when it can. */
function refusal(l: Row, e: { field: string; value: number }, completedCount: unknown, now: number): string {
  if (Array.isArray(l.bundleItems) && l.bundleItems.length) return 'That is a bundle. Change bundles in the Cleer app.';
  if (l.bookingStartsAt) return 'That is an appointment. Change appointments in the Cleer app.';
  if (e.field === 'stock') {
    if (!Number.isInteger(e.value) || e.value < 0 || e.value > MAX_CHAT_STOCK) return 'Send the number left as a whole number, like *white sneakers 5 left*.';
    if (l.preOrderDeliveryDate) return 'That is a pre-order item. Change its numbers in the Cleer app.';
    return '';
  }
  if (l.priceKind === 'QUOTE') return 'That item is priced by quote. Change it in the Cleer app.';
  if (e.value < RULES.orders.listingMinPrice) return `The price must be at least ${MONEY(RULES.orders.listingMinPrice)}.`;
  const cap = shopOrderCap(completedCount as any);
  if (cap != null && e.value > cap) return newSellerListingMessage();
  if (dropIsLive(l, now)) return 'That item has a price drop running. End the price drop in the Cleer app before changing the regular price.';
  return '';
}

export type EditReply = { text: string; session: WaSession | null };
const MENU_HINT = 'Reply *SHOP* for your shop menu.';

/** Step 1: find the one item and ask. `rows` are the seller's own listings, already scoped by the caller. */
export function proposeShopEdit(e: ShopEdit, rows: Row[], partial: boolean, completedCount: unknown, now: number): EditReply {
  const want = words(e.item);
  const hits = rows.filter(l => typeof l.title === 'string' && l.active !== false && want.every(w => words(l.title).some(x => x === w || x.startsWith(w))));
  const exact = hits.filter(l => words(l.title).join(' ') === want.join(' '));
  const found = exact.length === 1 ? exact : hits;
  if (!found.length) return { text: `I couldn’t find “${e.item}” in your shop${partial ? ' in the items I could check' : ''}. Use the item’s name as it is in your shop. Nothing was changed.\n${MENU_HINT}`, session: null };
  if (found.length > 1) return { text: [`More than one item matches “${e.item}”:`, ...found.slice(0, 5).map(l => `• ${l.title}`), 'Send it again with the full name. Nothing was changed.'].join('\n'), session: null };
  const l = found[0];
  if (e.add) {
    if (!Number.isInteger(l.stock)) return { text: `*${l.title}* has no number left counted. Send the total instead, like *${String(l.title).toLowerCase()} ${e.value} left*. Nothing was changed.`, session: null };
    e = { ...e, value: l.stock + e.value, add: false };
  }
  const no = refusal(l, e, completedCount, now);
  if (no) return { text: `*${l.title}*\n${no}\nNothing was changed.`, session: null };
  const was = e.field === 'price' ? l.price : l.stock ?? null;
  if (was === e.value) return { text: `*${l.title}* is already ${e.field === 'price' ? MONEY(e.value) : left(e.value)}. Nothing was changed.`, session: null };
  const line = e.field === 'price' ? `Price: ${typeof l.price === 'number' ? MONEY(l.price) : 'not set'} → *${MONEY(e.value)}*` : `In stock: ${left(l.stock ?? null)} → *${left(e.value)}*`;
  return { text: `*Change this item?*\n${l.title}\n${line}\n\nReply *YES* to change it, or *NO* to leave it.`,
    session: { step: 'shop_edit', draft: { listingId: l.id, field: e.field, value: e.value, at: now } } };
}

/** Step 2: the seller said YES. The item is read again and written only if it is still as it was read. */
export async function applyShopEdit(client: any, uid: string, storeId: string, draft: Row | undefined, completedCount: unknown, now: number): Promise<string> {
  const d = draft as EditDraft | undefined;
  if (!d || typeof d.listingId !== 'string' || !['price', 'stock'].includes(d.field) || typeof d.value !== 'number' || !(now - d.at < EDIT_CONFIRM_MS)) {
    return `That question has timed out. Nothing was changed. Send the change again.`;
  }
  const r = await client.models.Listing.get({ id: d.listingId });
  const l = r?.data;
  if (r?.errors?.length || !l || l.ownerId !== uid || l.storefrontId !== storeId || l.active === false) return 'That item is no longer in your shop. Nothing was changed.';
  const no = refusal(l, d, completedCount, now);
  if (no) return `*${l.title}*\n${no}\nNothing was changed.`;
  const change = d.field === 'price'
    ? { price: d.value, ...(typeof l.price === 'number' && d.value > l.price ? { lastPriceIncreaseAt: new Date(now).toISOString() } : {}) }
    : { stock: d.value };
  try {
    await moneyUpdate(client, 'Listing', { id: l.id, ...change }, { and: [unchanged('stock', l.stock), unchanged('price', l.price),
      unchanged('preOrderDeliveryDate', l.preOrderDeliveryDate), unchanged('category', l.category), unchanged('priceDropEndsAt', l.priceDropEndsAt)] });
  } catch {
    return `*${l.title}* changed while you were answering (a sale, or an edit in the app). Nothing was changed here. Send the change again.`;
  }
  return d.field === 'price' ? `*Done.* ${l.title} is now ${MONEY(d.value)}.` : `*Done.* ${l.title}: ${left(d.value)}.`;
}
