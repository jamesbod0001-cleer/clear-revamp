import { normalizePayCode, validPayCode } from '../pay-code-guard';

/**
 * What a seller may never be shown of a buyer's chat (shop-desk.ts): anything that could move the buyer's money or open
 * their account. Cleer pay codes and deal codes, PINs, one-time and handover codes, bank account numbers (10 digits),
 * BVN or NIN (11 digits not starting with 0), and card numbers (12 to 19 digits). Phone numbers stay: buyers give them
 * for delivery. A message that is only a short number is taken as a code, so a buyer offering a price writes it as
 * ₦15,000 or 15k (the warning says so); a number in a sentence is only hidden when the sentence talks about a code.
 */
export const HIDDEN = '[hidden by Cleer]';
const CODE_WORDS = /\b(?:pin|otp|code|token|pass\s?code|passw(?:or)?d|cvv|bvn|nin|handover|verification)\b/i;
/** Runs of digits, allowing the spaces and dashes people type between groups. Not after "+" or "₦" (a phone or a price). */
const DIGIT_RUN = /(?<![\d+₦])\d(?:[ -]?\d)*(?![\d])/g;
const DEAL_CODE = /\b[A-Z0-9]{4}-[A-Z0-9]{4}(?:-[A-Z0-9]{4})?\b/gi;
const PAY_CODE_WORD = /\b[A-Z]{2,6}\s?\d{2,3}\b/gi;
const SECRET_AFTER_WORD = /\b(?:password|passcode|pin|otp|verification code)\s*(?:is|:|=)\s*\S+/gi;

/** A Nigerian phone number as people write it: 0 and 10 more digits, or 234 and 10 more. */
const isPhone = (digits: string) => /^0[789]\d{9}$/.test(digits) || /^234[789]\d{9}$/.test(digits);

export function redactForSeller(raw: string): string {
  const text = String(raw ?? '').trim();
  // The whole message is a code: digits alone, or a Cleer pay code typed as one word ("HEAD45"; "size 43" is not one).
  if (/^\d{4,8}$/.test(text.replace(/[\s.-]/g, '')) || (/^[A-Za-z]{2,6}\d{2,3}$/.test(text) && validPayCode(normalizePayCode(text)))) return HIDDEN;
  const aboutCode = CODE_WORDS.test(text);
  let out = text.replace(SECRET_AFTER_WORD, HIDDEN).replace(DEAL_CODE, HIDDEN);
  if (aboutCode) out = out.replace(PAY_CODE_WORD, w => validPayCode(normalizePayCode(w)) ? HIDDEN : w);
  out = out.replace(DIGIT_RUN, run => {
    const digits = run.replace(/\D/g, '');
    if (isPhone(digits)) return run;
    if (digits.length >= 12 && digits.length <= 19) return HIDDEN; // a card
    if (digits.length === 10) return HIDDEN; // a bank account
    if (digits.length === 11 && !digits.startsWith('0')) return HIDDEN; // BVN or NIN
    if (aboutCode && digits.length >= 2 && digits.length <= 8) return HIDDEN; // "my pin is 1234", "pay code head 45"
    return run;
  });
  // Hidden parts side by side read as one.
  return out.replace(/(?:\[hidden by Cleer\][\s-]*){2,}/g, `${HIDDEN} `).trim();
}

export const sellerUnsafe = (text: string) => redactForSeller(text) !== String(text ?? '').trim();
