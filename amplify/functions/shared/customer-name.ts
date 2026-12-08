/** A customer's name as staff may set it: letters (any language), spaces, hyphens and apostrophes, 2 to 40 characters. */
const PART = /^[\p{L}\p{M}][\p{L}\p{M}' -]{0,38}[\p{L}\p{M}]$/u;

function tidy(value: unknown) {
  if (typeof value !== 'string') return null;
  const text = value.normalize('NFC').replace(/[’`]/g, "'").replace(/\s+/g, ' ').trim();
  if (!PART.test(text)) return null;
  // "adeola" or "ADEOLA" is typed in a hurry; a name with its own capitals ("McCarthy") is left as written.
  const oneCase = text === text.toLowerCase() || text === text.toUpperCase();
  return oneCase ? text.toLowerCase().replace(/(^|[ '-])(\p{L})/gu, (_m, gap, letter) => gap + letter.toUpperCase()) : text;
}

/** The cleaned first and last name, or null when either is not a usable name. */
export function cleanCustomerName(first: unknown, last: unknown) {
  const firstName = tidy(first), lastName = tidy(last);
  return firstName && lastName ? { firstName, lastName } : null;
}

/** A name that came from an ID check decides which bank accounts the customer can be paid to. */
export const nameIsVerified = (user: { nameLocked?: boolean | null } | null | undefined) => user?.nameLocked === true;
