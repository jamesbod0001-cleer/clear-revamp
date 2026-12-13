import { createHmac, timingSafeEqual } from 'node:crypto';

/**
 * Pay without an account, step 3: texts to a guest buyer. A guest has no app, so every update on their deal goes by
 * text to the number on the deal (invitedPhone), with their own tracking link. The link carries a key tied to that deal
 * and that number (HMAC with HANDOVER_CODE_KEY, its own label), so a link can't be guessed or moved to another deal.
 *
 * Safe by design for a high-risk market:
 * - The text never carries the delivery code, an address, the seller's bank or an amount the guest didn't see at
 *   checkout. The delivery code is on the tracking page, behind the key, and is shown only after the guest checks the
 *   item (a code in a text is the first thing a scammer asks the buyer to forward).
 * - Every text says Cleer never asks for codes, and has a "Not you?" link that stops the deal (guest-track.ts).
 * - Short: one SMS where possible (160 GSM-7 characters is one part; we allow two).
 */
export const GUEST_TEXT_MAX = 300;

const label = (agreementId: string, phone: string) => `guest-track:${agreementId}:${phone}`;

/** The key on a guest's tracking link: 16 url-safe characters. */
export function guestTrackKey(secret: string, agreementId: string, phone: string) {
  return createHmac('sha256', secret).update(label(agreementId, phone)).digest('base64url').slice(0, 16);
}

export function guestTrackKeyOk(secret: string, agreementId: string, phone: string, key: unknown) {
  if (!secret || typeof key !== 'string' || key.length !== 16) return false;
  const want = Buffer.from(guestTrackKey(secret, agreementId, phone)), got = Buffer.from(key);
  return got.length === want.length && timingSafeEqual(got, want);
}

/** The guest's order page (/o/, the app's public order page; /t/ is a shared trusted link). */
export const guestTrackLink = (base: string, shortCode: string, key: string) => `${base.replace(/\/$/, '')}/o/${shortCode}?k=${key}`;

/** Plain text for the SMS: no newlines or symbols a phone can't show, trimmed to the limit. */
const plain = (s: unknown) => String(s ?? '').replace(/[\r\n]+/g, ' ').replace(/[^\x20-\x7E₦]/g, '').replace(/\s+/g, ' ').trim();

/**
 * The text for one update. The heading is the deal's own activity heading ("Payment received", "Rider on the way").
 * Kept apart from the link so the link is never cut off.
 */
export function guestText(heading: unknown, link: string) {
  const tail = ` Track: ${link} Cleer never asks for your code. Not you? Open the link.`;
  const head = `Cleer: ${plain(heading) || 'Order update'}.`;
  return `${head.slice(0, Math.max(20, GUEST_TEXT_MAX - tail.length))}${tail}`;
}

/** The first text after paying (PayBtn-7: "We texted 0803 ••• 4567"). */
export function guestPaidText(sellerFirstName: unknown, link: string) {
  return guestText(`Paid and held safely. ${plain(sellerFirstName) || 'The seller'} has your order`, link);
}
