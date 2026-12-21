import { RULES } from '../rules';
import type { WaSession } from './store';

/**
 * Add a shop item from the chat (seller, connected number): a photo with the caption "<name> <price>" and, optionally,
 * how many are in stock ("Ankara dress 25000 5"). The bot shows what it read and publishes only on YES. The photo is
 * kept the way the app keeps one (the seller's own storefronts/<identity>/ folder, so the listing's photo rule passes),
 * and the item is saved through the app's own listing save (storefront-action upsertListing, as the seller), with every
 * check it has: the minimum price, the new-seller price cap, the photo ownership rule and the search labels.
 * Only JPEG, PNG or WebP pictures, at most PHOTO.maxBytes (the app's picture-import cap), from the provider's media hosts.
 */
export const PHOTO = { maxBytes: 1_400_000, perDay: 20, confirmMs: 15 * 60_000, maxStock: 100_000 } as const;
export type ChatPhoto = { provider: 'meta'; mediaId: string; mime?: string; caption?: string } | { provider: 'termii'; url: string; mime?: string; caption?: string };

export interface PhotoDeps {
  /** The seller's own shop, or null (no shop: they are sent to set one up). */
  shop(userId: string): Promise<{ id: string; handle: string; status: string } | null>;
  fetch(photo: ChatPhoto): Promise<{ bytes: Buffer; mime: string }>;
  /** Stores the picture in the seller's own shop folder and returns its key. Throws NO_STORAGE when the account has none yet. */
  save(userId: string, bytes: Buffer, mime: string): Promise<string>;
  /** storefront-action upsertListing as this seller. Throws "CODE|message" refusals as in the app. */
  publish(userId: string, payload: Record<string, unknown>): Promise<{ id?: string }>;
  limit(name: string, subject: string, max: number, windowSec: number): Promise<boolean>;
  webBase: string;
  now?: () => number;
}

/** A shop price as typed ("25000", "25k", "₦2,500"): shop items start at RULES.orders.listingMinPrice, below a deal's minimum. */
export function listingAmount(text: string): number | null {
  const m = /^₦?\s*(?:ngn|n)?\s*(\d[\d,.]*)\s*(k|m|thousand|million)?\s*(?:naira)?$/i.exec(text.trim());
  if (!m) return null;
  const value = Number(m[1].replace(/,/g, '')) * (m[2] ? ({ k: 1e3, thousand: 1e3, m: 1e6, million: 1e6 } as Record<string, number>)[m[2].toLowerCase()] : 1);
  return Number.isFinite(value) && value >= RULES.orders.listingMinPrice && value <= 1e9 ? Math.round(value * 100) / 100 : null;
}
const PRICE_WORD = /^(?:₦|ngn|n)?\d[\d,.]*(?:k|m)?$/i;
/** "Ankara dress 25000 5", "Ankara dress 25k", "iPhone 12, ₦250,000, 3 left" → name, price and stock (or null). Read from the end. */
export function parseCaption(caption: string): { title: string; price: number; stock: number | null } | null {
  const t = caption.normalize('NFKC').replace(/\s+/g, ' ').trim().replace(/\s?(?:naira)\b/gi, '').replace(/\s(left|pcs|pieces|in stock|remain|dey)$/i, '');
  if (t.length < 3 || t.length > 140) return null;
  const words = t.split(/\s+/).map(w => w.replace(/[,;:]+$/, '')).filter(Boolean);
  const read = (stock: number | null, priceWord: string | undefined, rest: string[]) => {
    const price = priceWord && PRICE_WORD.test(priceWord) ? listingAmount(priceWord) : null;
    const title = rest.join(' ').replace(/[\s:–-]+$/, '').replace(/\s(for|at|@)$/i, '').trim();
    return price && /\p{L}/u.test(title) && title.length >= 2 && title.length <= 80 ? { title, price, stock } : null;
  };
  const last = words.at(-1) ?? '';
  if (/^\d{1,6}$/.test(last) && Number(last) <= PHOTO.maxStock && words.length >= 3) {
    // "iPhone 12 25000" is a price, not 12 naira with 25000 in stock: a stock reading needs a real price before it.
    const withStock = read(Number(last), words.at(-2), words.slice(0, -2));
    if (withStock && withStock.price >= RULES.orders.listingMinPrice) return withStock;
  }
  return read(null, last, words.slice(0, -1));
}

/** The picture is one of the kinds a listing takes, by its first bytes (never by what the sender says it is). */
export function pictureKind(bytes: Buffer): 'image/jpeg' | 'image/png' | 'image/webp' | null {
  if (bytes.length > 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return 'image/jpeg';
  if (bytes.length > 8 && bytes.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))) return 'image/png';
  if (bytes.length > 12 && bytes.subarray(0, 4).toString('latin1') === 'RIFF' && bytes.subarray(8, 12).toString('latin1') === 'WEBP') return 'image/webp';
  return null;
}

const MONEY = (n: number) => '₦' + Math.round(n).toLocaleString('en-NG');
const HOW = 'Send the photo again with a caption like *Ankara dress 25000* (or *Ankara dress 25000 5* for 5 in stock).';
const refusal = (e: any, fallback: string) => { const m = /^[A-Z_]+\|(.{1,200})$/s.exec(String(e?.message ?? '')); return m && !/^[A-Z_]+$/.test(m[1]) ? m[1] : fallback; };
type Out = { text: string; session: WaSession | null };

/** A photo arrived from a connected seller: read the caption, keep the picture, and ask before publishing. */
export async function photoTurn(photo: ChatPhoto, userId: string, d: PhotoDeps): Promise<Out> {
  const read = parseCaption(photo.caption ?? '');
  if (!read) return { text: `*Add this to your shop?*\nI need the item’s name and price in the caption. ${HOW}\n\nCleer never confirms a payment from a screenshot.`, session: null };
  if (read.price < RULES.orders.listingMinPrice) return { text: `The price must be at least ${MONEY(RULES.orders.listingMinPrice)}. ${HOW}`, session: null };
  const shop = await d.shop(userId);
  if (!shop) return { text: 'You don’t have a Cleer shop yet. Reply *SETUP SHOP* to open one, then send the photo again.', session: null };
  if (!(await d.limit('waPhotoListing', userId, PHOTO.perDay, 86_400))) return { text: `You’ve added ${PHOTO.perDay} items from photos today. Add more tomorrow, or in the Cleer app.`, session: null };
  let file: { bytes: Buffer; mime: string };
  try { file = await d.fetch(photo); } catch { return { text: 'I couldn’t open that photo. Send it again, or add the item in the Cleer app.', session: null }; }
  const kind = file.bytes.length <= PHOTO.maxBytes ? pictureKind(file.bytes) : null;
  if (!kind) return { text: 'That photo is too big or isn’t a JPEG, PNG or WebP picture. Send a smaller photo.', session: null };
  let key: string;
  try { key = await d.save(userId, file.bytes, kind); }
  catch (e: any) {
    return { text: String(e?.message) === 'NO_STORAGE' ? 'Sign in to the Cleer app once on your phone, then send the photo again (your shop’s photo folder is made when you first sign in).'
      : 'I couldn’t keep that photo just now. Try again in a minute.', session: null };
  }
  const now = (d.now ?? Date.now)();
  return { text: ['*New item for your shop*', `${read.title} · *${MONEY(read.price)}*`, read.stock == null ? 'Stock: not counted' : `In stock: ${read.stock}`, '',
    'Buyers see it on your shop page with this photo. Reply *YES* to publish it, or *NO* to leave it.'].join('\n'),
    session: { step: 'l_confirm', draft: { title: read.title, price: read.price, stock: read.stock, key, at: now } } };
}

/** YES / NO to the preview. */
export async function photoConfirm(text: string, userId: string, session: WaSession, d: PhotoDeps): Promise<Out | null> {
  const t = text.normalize('NFKC').trim().replace(/[.!]+$/, '');
  const yes = /^(yes|y|ok|okay|publish|oya|post it)$/i.test(t), no = /^(no|n|cancel|leave it)$/i.test(t);
  if (!yes && !no) return null;
  if (no) return { text: 'OK, nothing was added to your shop.', session: null };
  const x = session.draft ?? {};
  if (!((d.now ?? Date.now)() - Number(x.at) < PHOTO.confirmMs) || typeof x.key !== 'string' || typeof x.title !== 'string' || typeof x.price !== 'number') {
    return { text: `That preview has timed out. Nothing was added. ${HOW}`, session: null };
  }
  const shop = await d.shop(userId);
  if (!shop) return { text: 'You don’t have a Cleer shop yet. Reply *SETUP SHOP*.', session: null };
  try {
    await d.publish(userId, { title: x.title, price: x.price, ...(typeof x.stock === 'number' ? { stock: x.stock } : {}), category: 'physical_goods', photos: [{ key: x.key }], active: true });
  } catch (e) { return { text: `${refusal(e, 'The item wasn’t saved.')} Nothing was added.`, session: null }; }
  return { text: [`✅ *Published: ${x.title} · ${MONEY(x.price)}*`, shop.status === 'LIVE' ? new URL(`/s/${shop.handle}`, d.webBase).href : 'Your shop isn’t live yet: buyers see the item once it is.',
    '', 'Send another photo to add more. To change the price later, say it: *' + x.title.toLowerCase().slice(0, 30) + ' now 20000*.'].join('\n'), session: null };
}
