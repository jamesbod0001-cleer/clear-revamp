/**
 * Bank-Check (abroad sign-up, prototype v2 ab4): what the name on a ₦50 transfer says about the account it came from.
 * The match itself is name-match.ts (the same rule as every payout account); this only says which kind of answer
 * the person sees:
 *  MATCHED          the bank prints the verified name in the same order
 *  CLOSE_MATCH      the same names, in another order or with a middle name or initial (accepted, as payouts are)
 *  SURNAME_CHANGED  first name matches, surname does not: a new surname after marriage or a deed poll. Not accepted
 *                   on its own; the person can upload proof for a person at Cleer to review.
 *  BUSINESS         a company or business-name account. Personal sign-up needs a personal account.
 *  NOT_YOURS        anyone else's account (a parent's, a spouse's, a friend's)
 */
export type BankNameOutcome = 'MATCHED' | 'CLOSE_MATCH' | 'SURNAME_CHANGED' | 'BUSINESS' | 'NOT_YOURS';

const words = (s: string) => s.toUpperCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^A-Z ]/g, ' ').split(/\s+/).filter(Boolean);

/** Words Nigerian banks print on company and business-name accounts, never on a personal account. */
const BUSINESS_WORDS = new Set(['LTD', 'LIMITED', 'PLC', 'ENTERPRISE', 'ENTERPRISES', 'VENTURE', 'VENTURES', 'CONCEPT', 'CONCEPTS', 'GLOBAL',
  'INTEGRATED', 'SERVICES', 'INVESTMENT', 'INVESTMENTS', 'INDUSTRIES', 'TECHNOLOGIES', 'TECHNOLOGY', 'SOLUTIONS', 'HOLDINGS',
  'INTERNATIONAL', 'RESOURCES', 'COMPANY', 'NIGERIA', 'NIG', 'STORES', 'AGENCY', 'MERCHANTS', 'TRADING', 'LLC', 'INC']);

export function isBusinessName(name: string): boolean {
  return words(name).some(w => BUSINESS_WORDS.has(w));
}

/** `matched` is name-match.ts's verdict for the whole name (score at or above the payout minimum). */
export function bankNameOutcome(legalFirst: string, legalLast: string, sender: string, matched: boolean): BankNameOutcome {
  if (isBusinessName(sender)) return 'BUSINESS';
  const given = words(sender), first = words(legalFirst), last = words(legalLast);
  if (matched) {
    // The verified words appear in the same order (extra middle names in between are fine).
    let i = 0;
    for (const w of given) if (w === [...first, ...last][i]) i++;
    return i === first.length + last.length ? 'MATCHED' : 'CLOSE_MATCH';
  }
  // Every first-name word is there, no surname word is, and the bank shows at least one other full word: a new surname.
  const firstThere = first.length > 0 && first.every(w => given.includes(w));
  const lastGone = last.length > 0 && last.every(w => !given.includes(w));
  const other = given.filter(w => !first.includes(w) && w.length >= 2);
  return firstThere && lastGone && other.length >= 1 ? 'SURNAME_CHANGED' : 'NOT_YOURS';
}
