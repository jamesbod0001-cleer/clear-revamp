import { createHash } from 'node:crypto';
import { listAll } from './list-all';

/**
 * Short referral codes like TUNDE8K2: up to five letters of the first name plus three characters.
 * Old 25-character codes keep working as `referralCodeLegacy`, so codes people already shared still count.
 */
const ALPHABET = '23456789ABCDEFGHJKMNPQRSTUVWXYZ'; // no 0/O, 1/I/L
const isLegacy = (code: unknown) => typeof code === 'string' && /^CLEER[0-9A-F]{20}$/.test(code);

export function shortReferralCode(firstName: unknown, seed: string, attempt = 0): string {
  const name = String(firstName ?? '').normalize('NFKD').toUpperCase().replace(/[^A-Z]/g, '').slice(0, 5) || 'CLEER';
  const hash = createHash('sha256').update(`${seed}:${attempt}`).digest();
  // More tail characters on later attempts, so a common name never runs out of codes.
  const tail = Array.from({ length: 3 + Math.floor(attempt / 4) }, (_, i) => ALPHABET[hash[i] % ALPHABET.length]).join('');
  return name + tail;
}

/** Everyone whose current or old code is this one. */
export async function usersWithReferralCode(client: any, code: string) {
  const byCode = await listAll<any>(nextToken => client.models.User.list({ filter: { or: [{ referralCode: { eq: code } }, { referralCodeLegacy: { eq: code } }] }, nextToken }));
  return byCode.filter(u => u.referralCode === code || u.referralCodeLegacy === code);
}

/** The user's short code, creating it (or replacing an old long one) when needed. */
export async function ensureReferralCode(client: any, me: any, sub: string): Promise<string> {
  if (me.referralCode && !isLegacy(me.referralCode)) return me.referralCode;
  for (let attempt = 0; attempt < 12; attempt++) {
    const code = shortReferralCode(me.legalFirstName ?? me.firstName, sub, attempt);
    if ((await usersWithReferralCode(client, code)).some(u => u.id !== sub)) continue;
    await client.models.User.update({ id: sub, referralCode: code, ...(isLegacy(me.referralCode) ? { referralCodeLegacy: me.referralCode } : {}) });
    return code;
  }
  throw new Error('REFERRAL_CODE_UNAVAILABLE');
}
