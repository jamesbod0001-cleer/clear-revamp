import { RULES } from './rules';
import { hmac } from './limits';
import { ageRejection } from './identity-policy';
import { identityOwner } from './identity-verification-flow';
import { canonicalPhone } from './contact-claims';
import { guestKey } from './guest-risk';
import { withinRateLimit } from './rate-limit';
import type { IdentityProvider } from './providers/identity-provider';

/**
 * A guest's Tier 1 check (CBN tiered KYC: BVN or NIN, checked automatically, not self-declared). After the texted code
 * the guest gives their BVN. It passes only when:
 * - the bank's record for that BVN lists the same phone number the code was texted to (so a stolen BVN is no use
 *   without its owner's phone, and a stolen phone is no use without its owner's BVN);
 * - the holder is 18 or over;
 * - the BVN isn't on a Cleer account (that person signs in instead) and isn't already tied to another guest number;
 * - the number hasn't used up its RULES.guestPay.idTriesPerDay lookups today.
 * Cleer keeps only a keyed fingerprint of the BVN, never the number itself. Every failure is the same plain message,
 * so nobody learns whether a BVN exists or whose it is.
 */
const G = RULES.guestPay;
const fail = (code: string, msg: string): never => { const e = new Error(`${code}|${msg}`); e.name = code; throw e; };
const NO = 'We couldn’t confirm that BVN for this number. Check it, or pay with a Cleer account.';

export type GuestIdDeps = { provider: IdentityProvider; pepper: string; limit?: typeof withinRateLimit; now?: number };

export async function verifyGuestBvn(client: any, phone: string, rawBvn: unknown, deps: GuestIdDeps): Promise<{ firstName: string }> {
  const { provider, pepper, limit = withinRateLimit, now = Date.now() } = deps;
  const bvn = String(rawBvn ?? '').replace(/\s/g, '');
  if (!/^\d{11}$/.test(bvn)) fail('BAD_BVN', 'Enter your 11-digit BVN.');
  if (!pepper || !provider.lookupBvn) fail('UNAVAILABLE', 'Paying without an account isn’t available right now.');
  if (!(await limit('guestBvn', guestKey(phone), G.idTriesPerDay, 86_400))) fail('TOO_MANY', 'Too many tries today. Pay with a Cleer account, or try again tomorrow.');
  let record;
  try { record = await provider.lookupBvn!(bvn); } catch { fail('UNAVAILABLE', 'We couldn’t check your BVN just now. Try again in a few minutes.'); }
  if (!record?.found) fail('ID_NOT_CONFIRMED', NO);
  const onRecord = (record!.phones ?? []).map(p => canonicalPhone(p.startsWith('0') ? `+234${p.slice(1)}` : p.startsWith('+') ? p : `+${p}`));
  if (!onRecord.includes(phone)) fail('ID_NOT_CONFIRMED', NO);
  if (ageRejection(record!.dob, new Date(now))) fail('ID_NOT_CONFIRMED', NO);
  const hash = hmac(`BVN:${bvn}`, pepper);
  if (await identityOwner(client, '', [hash])) fail('HAS_ACCOUNT', 'This BVN is on a Cleer account. Sign in to pay.');
  // One BVN, one guest number: claimed once, and only ever by the same number.
  const id = `GUEST|${hash}`, owner = `guest:${guestKey(phone)}`;
  const made = await client.models.IdentityClaim.create({ id, userId: owner, createdAt: new Date(now).toISOString() });
  if (made?.errors?.length || !made?.data) {
    const { data: held } = await client.models.IdentityClaim.get({ id });
    if (held?.userId !== owner) fail('ID_NOT_CONFIRMED', NO);
  }
  return { firstName: String(record!.firstName ?? '').trim().split(/\s+/)[0] };
}
