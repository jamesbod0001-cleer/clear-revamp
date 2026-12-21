import { createHmac, timingSafeEqual } from 'node:crypto';
import { inflateSync } from 'node:zlib';
import { decodePng, encodePng, type RgbImage } from './png';
import { WA_CARD_GLYPHS, WA_CARD_STAGES } from './wa-card-glyphs';

/**
 * The branded card at the top of a WhatsApp deal message (design: the "Deal created" card): the stage's headline, its
 * status and tracker step, and the deal's own amount. The cards are drawn by scripts/wa-cards/generate.py with the
 * amount left blank (<site>/wa/base/<stage>.png); the wa-card function writes each deal's amount into its card.
 *
 * A card's address carries the stage and the amount, signed with WA_CARD_KEY, so nobody can have Cleer's site draw a
 * Cleer card with words or an amount Cleer didn't send. Without the key (or without an amount) the card goes without
 * an amount: <site>/wa/wa-<stage>.png. The amount is all the address shows: no name, item, code or number.
 */
export type CardStage = typeof WA_CARD_STAGES[number];
export type CardSpec = { stage: CardStage; amount?: unknown };
export const CARD_STAGES: readonly CardStage[] = WA_CARD_STAGES;
/** Changes when the drawn cards change, so a cached old card is never served for a new address. */
export const CARD_VERSION = 'c2';
/** Largest amount drawn: ₦999,999,999,999 (the smallest size fits it). Anything larger goes without an amount. */
export const CARD_MAX_AMOUNT = 999_999_999_999;

const isStage = (s: unknown): s is CardStage => typeof s === 'string' && (CARD_STAGES as readonly string[]).includes(s);
/** A usable signing key: WA_CARD_KEY when it is long enough to be a real secret. */
export const cardKey = (source: Record<string, string | undefined> = process.env) => {
  const k = source.WA_CARD_KEY?.trim() ?? '';
  return k.length >= 32 ? k : '';
};
const sign = (key: string, stage: string, amount: number) =>
  createHmac('sha256', key).update(`wa-card:${CARD_VERSION}:${stage}:${amount}`).digest('base64url').slice(0, 22);

/** Whole naira, as the card shows it. Null for anything that can't be drawn. */
export function cardAmount(amount: unknown): number | null {
  const n = Math.round(Number(amount));
  return Number.isFinite(n) && n > 0 && n <= CARD_MAX_AMOUNT ? n : null;
}

/** The card's file under the media base (<site>/wa): drawn with the amount when it can be, else the plain card. */
export function cardFile(spec: CardSpec, key: string): string {
  if (!isStage(spec.stage)) throw new Error('WA_CARD_UNKNOWN');
  const amount = cardAmount(spec.amount);
  if (!key || amount === null) return `wa-${spec.stage}.png`;
  return `card/${CARD_VERSION}-${spec.stage}-${amount}-${sign(key, spec.stage, amount)}.png`;
}

/** The card's full address under the media base (https://<site>/wa), or '' when there is no usable base. */
export function cardUrl(spec: CardSpec, base: string, key: string): string {
  const b = base.replace(/\/+$/, '');
  if (!/^https:\/\/[^\s/]+(\/[^\s]*)?$/.test(b)) return '';
  try { return `${b}/${cardFile(spec, key)}`; } catch { return ''; }
}

/** The stage and amount from a card's address (/wa/card/…), or null when it isn't one Cleer signed. */
export function parseCardPath(path: string, key: string): { stage: CardStage; amount: number } | null {
  if (!key) return null;
  const m = new RegExp(`^/wa/card/${CARD_VERSION}-([a-z]{3,12})-([1-9]\\d{0,11})-([A-Za-z0-9_-]{22})\\.png$`).exec(path);
  if (!m || !isStage(m[1])) return null;
  const amount = cardAmount(m[2]);
  if (amount === null || String(amount) !== m[2]) return null;
  const want = Buffer.from(sign(key, m[1], amount)), got = Buffer.from(m[3]);
  return want.length === got.length && timingSafeEqual(want, got) ? { stage: m[1], amount } : null;
}

/** ₦1,250,000: the characters the card has glyphs for. */
export const amountText = (amount: number) => `₦${String(amount).replace(/\B(?=(\d{3})+(?!\d))/g, ',')}`;

type Glyph = { w: number; h: number; x: number; y: number; adv: number; a: string };
const masks = new Map<string, Buffer>();
const mask = (key: string, g: Glyph) => {
  let m = masks.get(key);
  if (!m) { m = inflateSync(Buffer.from(g.a, 'base64')); masks.set(key, m); }
  return m;
};

/** Writes [text] into the card's amount space, at the largest size that fits it. */
export function drawAmount(img: RgbImage, text: string): RgbImage {
  const { amount: spot, sizes } = WA_CARD_GLYPHS;
  const glyphs = (s: (typeof sizes)[number]) => [...text].map(ch => (s.chars as Record<string, Glyph>)[ch]);
  const size = sizes.find(s => glyphs(s).every(Boolean) && glyphs(s).reduce((w, g) => w + g.adv, 0) <= spot.maxWidth);
  if (!size) throw new Error('WA_CARD_AMOUNT');
  const [r, g, b] = spot.color;
  let pen = spot.x;
  for (const ch of text) {
    const gl = (size.chars as Record<string, Glyph>)[ch];
    const m = mask(`${size.size}:${ch}`, gl);
    const left = Math.round(pen + gl.x), top = spot.baseline + gl.y;
    for (let y = 0; y < gl.h; y++) {
      const py = top + y;
      if (py < 0 || py >= img.height) continue;
      for (let x = 0; x < gl.w; x++) {
        const px = left + x, alpha = m[y * gl.w + x];
        if (!alpha || px < 0 || px >= img.width) continue;
        const o = (py * img.width + px) * 3, k = alpha / 255;
        img.data[o] = Math.round(img.data[o] + (r - img.data[o]) * k);
        img.data[o + 1] = Math.round(img.data[o + 1] + (g - img.data[o + 1]) * k);
        img.data[o + 2] = Math.round(img.data[o + 2] + (b - img.data[o + 2]) * k);
      }
    }
    pen += gl.adv;
  }
  return img;
}

/** The card for one deal: its stage's blank card with the amount written in, as a PNG. */
export const renderCard = (blankCard: Buffer, amount: number) => encodePng(drawAmount(decodePng(blankCard), amountText(amount)));
