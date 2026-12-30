import { inflateSync } from 'node:zlib';
import { decodePng, encodePng, type RgbImage } from './png';
import { publicName } from './public-name';
import { LINK_CARD_GLYPHS, LINK_CARD_VERSION, type LinkCardAtlas, type LinkCardSpot } from './link-card-glyphs';

/**
 * The picture a shared deal link (/a/<code>) shows in WhatsApp and other link previews: a business card naming who made
 * the deal, the item, the amount and the link's code (design approved 30 Dec 2026). The cards are drawn by
 * scripts/wa-cards/link_card.py with those parts left blank (<site>/link-card/<version>-<variant>.png); the
 * link-preview function writes each deal's own into its card, from glyphs drawn by the same script.
 *
 * It shows only what the deal's page shows someone signed out who opens the link (preview-agreement): a link locked
 * to a phone number, expired, revoked, accepted, closed or unknown, a rider's pay-at-the-door link, a guest order and a
 * deal paying into a bank account the buyer named all get Cleer's own card (<version>-generic.png) instead. Its
 * address carries only the code, which the link has.
 */
export { LINK_CARD_VERSION };
export type LinkCardVariant = 'sender' | 'recipient';
export type LinkCard = { variant: LinkCardVariant; name: string | null; item: string | null; amount: number; code: string };

/** Largest amount drawn (the smallest size fits it). */
export const LINK_CARD_MAX_AMOUNT = 999_999_999_999;
const OPEN = ['AWAITING_RECIPIENT', 'AWAITING_FUNDING'];
const INACTIVE_ACCOUNT = ['FROZEN', 'CLOSED', 'PAUSED', 'SUSPENDED'];

/** The code of a card's address, /a/<code>.png, or null when the path isn't one. */
export function linkCardCode(path: string): string | null {
  const m = /^\/a\/([A-Za-z0-9-]{4,20})\.png$/.exec(path);
  return m ? m[1].toUpperCase() : null;
}

/**
 * The buyer named the bank account the money goes to: only that account's owner may see the deal, so the deal's page
 * shows nothing of it until they sign in (owner decision, 30 Dec 2026), and nor does its preview.
 */
export const paysNamedAccount = (ag: any): boolean => !!ag?.payoutLocked;

/** The deal's maker is the buyer, paying (rather than the seller asking to be paid). */
export function creatorPays(ag: any): boolean {
  if (ag?.initiatorRole) return ag.initiatorRole === 'SENDER';
  return !!ag?.initiatorId && ag.initiatorId === ag.senderId;
}

/**
 * What one deal's card shows, or null for Cleer's own card. The same rules as the deal's page for someone signed out
 * (preview-agreement), a little stricter: anything that page would not show in full gets null.
 */
export function linkCardFor(ag: any, creator: any, now = Date.now()): LinkCard | null {
  if (!ag?.shortCode) return null;
  if (ag.paymentLinkId && ag.acceptBy) return null;                 // a guest order: private to its buyer
  if (ag.linkRevokedAt || ag.acceptedAt) return null;               // revoked, or already taken up
  if (ag.linkExpiresAt && !(Date.parse(ag.linkExpiresAt) >= now)) return null;
  if (!OPEN.includes(ag.status ?? '')) return null;                 // accepted, paid, closed, draft…
  if (ag.activeShipmentId) return null;                             // a rider's pay-at-the-door link
  if (ag.linkLocked !== false && ag.invitedPhone) return null;      // only the invited number sees the details
  if (paysNamedAccount(ag)) return null;                            // only the named account's owner sees the details
  if ((ag.currency ?? 'NGN') !== 'NGN') return null;
  if (creator && INACTIVE_ACCOUNT.includes(creator.accountStatus ?? '')) return null;
  const amount = Math.round(Number(ag.amount));
  if (!Number.isFinite(amount) || amount <= 0 || amount > LINK_CARD_MAX_AMOUNT) return null;
  return {
    variant: creatorPays(ag) ? 'sender' : 'recipient',
    name: publicName(creator),
    item: String(ag.description ?? '') || null,
    amount,
    code: String(ag.shortCode).toUpperCase(),
  };
}

// ---- Glyphs -------------------------------------------------------------------------------------------------------

type Glyph = { w: number; h: number; x: number; y: number; adv: number; at: number };
type Font = { size: number; glyphs: Map<string, Glyph>; masks: Buffer };
const fonts = new Map<LinkCardAtlas, Font>();

/** One size's glyphs, unpacked on first use (see atlas() in scripts/wa-cards/link_card.py). */
function load(atlas: LinkCardAtlas): Font {
  let f = fonts.get(atlas);
  if (f) return f;
  const raw = inflateSync(Buffer.from(atlas.z, 'base64'));
  const chars = [...atlas.chars], glyphs = new Map<string, Glyph>();
  let at = chars.length * 6;
  chars.forEach((ch, i) => {
    const o = i * 6, g = { w: raw[o], h: raw[o + 1], x: raw.readInt8(o + 2), y: raw.readInt8(o + 3), adv: raw.readUInt16BE(o + 4) / 16, at };
    glyphs.set(ch, g);
    at += g.w * g.h;
  });
  f = { size: atlas.size, glyphs, masks: raw.subarray(0, at) };
  fonts.set(atlas, f);
  return f;
}

const width = (f: Font, text: string) => [...text].reduce((w, ch) => w + (f.glyphs.get(ch)?.adv ?? 0), 0);

/**
 * [text] in the characters [spot] has, or null when it can't be written. A character the font lacks is tried without
 * its accents ("ǹ" as "n", "ọ́" as "ọ"); a letter still missing gives null (a name or item spelt wrong is worse than
 * none); anything else missing (an emoji, a symbol) is left out when [dropSymbols], else gives null.
 */
export function cardText(spot: LinkCardSpot, text: unknown, dropSymbols: boolean): string | null {
  const have = load(spot.sizes[0]).glyphs;
  const out: string[] = [];
  for (const ch of String(text ?? '').normalize('NFC').replace(/\s+/g, ' ').trim()) {
    if (have.has(ch)) { out.push(ch); continue; }
    if (/\p{M}/u.test(ch)) continue;                                  // a mark with no letter to sit on, as drawn
    const bare = ch.normalize('NFD').replace(/\p{M}/gu, '');
    if (bare && [...bare].every(c => have.has(c))) { out.push(...bare); continue; }
    if (/[\p{L}\p{N}]/u.test(ch) || !dropSymbols) return null;
  }
  const s = out.join('').replace(/ {2,}/g, ' ').trim();
  return /[\p{L}\p{N}]/u.test(s) ? s : null;
}

/** The largest size [text] fits at, else the smallest with the end cut off and "…". */
function fit(spot: LinkCardSpot, text: string, shrink: boolean): { font: Font; text: string } {
  const sizes = shrink ? spot.sizes : spot.sizes.slice(0, 1);
  for (const a of sizes) {
    const f = load(a);
    if (width(f, text) <= spot.maxWidth) return { font: f, text };
  }
  const f = load(sizes[sizes.length - 1]);
  const chars = [...text];
  while (chars.length && width(f, chars.join('').trimEnd() + '…') > spot.maxWidth) chars.pop();
  return { font: f, text: chars.join('').trimEnd() + '…' };
}

/** Blends [text] into [img] with its pen starting at [x] on [spot]'s baseline. */
function draw(img: RgbImage, spot: LinkCardSpot, f: Font, text: string, x: number) {
  const [r, g, b] = spot.color;
  let pen = x;
  for (const ch of text) {
    const gl = f.glyphs.get(ch);
    if (!gl) throw new Error('LINK_CARD_GLYPH');
    const left = Math.round(pen + gl.x), top = spot.baseline + gl.y;
    for (let y = 0; y < gl.h; y++) {
      const py = top + y;
      if (py < 0 || py >= img.height) continue;
      for (let i = 0; i < gl.w; i++) {
        const px = left + i, a = f.masks[gl.at + y * gl.w + i];
        if (!a || px < 0 || px >= img.width) continue;
        const o = (py * img.width + px) * 3, k = a / 15;
        img.data[o] = Math.round(img.data[o] + (r - img.data[o]) * k);
        img.data[o + 1] = Math.round(img.data[o + 1] + (g - img.data[o + 1]) * k);
        img.data[o + 2] = Math.round(img.data[o + 2] + (b - img.data[o + 2]) * k);
      }
    }
    pen += gl.adv;
  }
}

/** ₦1,250,000 */
export const cardAmountText = (amount: number) => `₦${String(amount).replace(/\B(?=(\d{3})+(?!\d))/g, ',')}`;

/** The name line when the maker has no name to show yet. */
export const nameless = (variant: LinkCardVariant) => (variant === 'sender' ? 'Your buyer' : 'Your seller');

/** Writes one deal's parts into its blank card. Exported for tests; renderLinkCard is the PNG in, PNG out. */
export function drawLinkCard(img: RgbImage, card: LinkCard): RgbImage {
  const { name: N, item: I, amount: A, code: C } = LINK_CARD_GLYPHS;
  const amount = cardText(A, cardAmountText(card.amount), false);
  if (!amount) throw new Error('LINK_CARD_AMOUNT');
  const name = cardText(N, card.name, false) ?? nameless(card.variant);
  const n = fit(N, name, true);
  draw(img, N, n.font, n.text, N.x!);
  const item = cardText(I, card.item, true);
  if (item) { const t = fit(I, item, false); draw(img, I, t.font, t.text, I.x!); }
  const a = fit(A, amount, true);
  if (a.text !== amount) throw new Error('LINK_CARD_AMOUNT');     // an amount is never cut short
  draw(img, A, a.font, a.text, A.x!);
  const code = cardText(C, card.code, false);
  if (code) { const c = fit(C, code, false); draw(img, C, c.font, c.text, C.right! - width(c.font, c.text)); }
  return img;
}

/** One deal's card as a PNG, from its blank card. Throws if it can't be drawn; the caller sends Cleer's own card. */
export const renderLinkCard = (blank: Buffer, card: LinkCard) => encodePng(drawLinkCard(decodePng(blank), card));
