import { normalizePayCode, validPayCode } from '../pay-code-guard';

/**
 * What a seller may never be shown of a buyer's chat (shop-desk.ts): anything that could move the buyer's money or open
 * their account. Cleer pay codes and deal codes, PINs, one-time and handover codes, bank account numbers (10 digits),
 * BVN or NIN (11 digits not starting with 0), and card numbers (12 to 19 digits). Phone numbers stay: buyers give them
 * for delivery. A message that is only a short number is taken as a code, so a buyer offering a price writes it as
 * ₦15,000 or 15k (the warning says so); a number in a sentence is only hidden when the sentence talks about a code.
 *
 * Product and model names typed as one word (iPhone13, PS5, S23Ultra, Samsung A54) are not codes. Cleer's pay codes are
 * 2 to 4 letters from the item's title and 2 or 3 digits (pay-code-guard.ts payCodeFor: HEAD45, IPHO123), so longer
 * words with digits pass. Digits straight after letters are part of a name, unless the letters are a code word
 * (PIN1234, OTP482913). Two digits on their own are not a code (iPhone 13); PINs, one-time and handover codes are longer,
 * and a CVV is three. Account, card, BVN and NIN numbers are hidden wherever they appear.
 * Known gap: a 2 to 4 letter word and 2 or 3 digits in a sentence about a code ("Note 12 code") reads as a pay code.
 */
export const HIDDEN = '[hidden by Cleer]';
const CODE_WORDS = /\b(?:pin|otp|code|token|pass\s?code|passw(?:or)?d|cvv|bvn|nin|handover|verification)\b/i;
/** Runs of digits, allowing the spaces and dashes people type between groups. Not after "+" or "₦" (a phone or a price). */
const DIGIT_RUN = /(?<![\d+₦])\d(?:[ -]?\d)*(?![\d])/g;
const DEAL_CODE = /\b[A-Z0-9]{4}-[A-Z0-9]{4}(?:-[A-Z0-9]{4})?\b/gi;
/** A pay code as Cleer makes them (payCodeFor), typed with or without a space: "HEAD45", "head 45". */
const PAY_CODE_WORD = /\b[A-Z]{2,4}\s?\d{2,3}\b/gi;
const ISSUED_PAY_CODE = /^[A-Za-z]{2,4}\d{2,3}$/;
/** A code word with the code typed straight after it: "PIN1234", "otp482913". */
const GLUED_CODE_WORD = /(?:pin|otp|code|cvv|token|pass(?:code|word)?|bvn|nin|handover|verification)$/i;
const SECRET_AFTER_WORD = /\b(?:password|passcode|pin|otp|verification code)\s*(?:is|:|=)\s*\S+/gi;

/** A Nigerian phone number as people write it: 0 and 10 more digits, or 234 and 10 more. */
const isPhone = (digits: string) => /^0[789]\d{9}$/.test(digits) || /^234[789]\d{9}$/.test(digits);

export function redactForSeller(raw: string): string {
  const text = String(raw ?? '').trim();
  // The whole message is a code: digits alone, or a Cleer pay code typed as one word ("HEAD45"; "size 43" is not one).
  if (/^\d{4,8}$/.test(text.replace(/[\s.-]/g, '')) || (ISSUED_PAY_CODE.test(text) && validPayCode(normalizePayCode(text)))) return HIDDEN;
  const aboutCode = CODE_WORDS.test(text);
  let out = text.replace(SECRET_AFTER_WORD, HIDDEN).replace(DEAL_CODE, HIDDEN);
  if (aboutCode) out = out.replace(PAY_CODE_WORD, w => validPayCode(normalizePayCode(w)) ? HIDDEN : w);
  out = out.replace(DIGIT_RUN, (run: string, at: number, whole: string) => {
    const digits = run.replace(/\D/g, '');
    if (isPhone(digits)) return run;
    if (digits.length >= 12 && digits.length <= 19) return HIDDEN; // a card
    if (digits.length === 10) return HIDDEN; // a bank account
    if (digits.length === 11 && !digits.startsWith('0')) return HIDDEN; // BVN or NIN
    if (digits.length > 8) return run;
    const before = /[A-Za-z]+$/.exec(whole.slice(0, at))?.[0];
    if (before) return GLUED_CODE_WORD.test(before) && digits.length >= 3 ? HIDDEN : run; // "PIN1234"; "iPhone13", "S23Ultra" stay
    if (aboutCode && digits.length >= 3) return HIDDEN; // "my pin is 1234", "cvv 123"
    return run;
  });
  // Hidden parts side by side read as one.
  return out.replace(/(?:\[hidden by Cleer\][\s-]*){2,}/g, `${HIDDEN} `).trim();
}

export const sellerUnsafe = (text: string) => redactForSeller(text) !== String(text ?? '').trim();
