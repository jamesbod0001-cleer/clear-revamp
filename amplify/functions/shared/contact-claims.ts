import { createHash } from 'node:crypto';

/**
 * One email and one phone per live account.
 *
 * Gmail delivers `ken.nedy+2@gmail.com` and `kennedy@gmail.com` to one inbox, and most providers ignore a `+tag`,
 * so an exact-match check would see each spelling as a new customer. Claims are kept on the canonical form, in the
 * IdentityClaim table under an `EMAIL#` or `PHONE#` prefix, so two accounts cannot take one contact even at the same moment.
 */

const GMAIL = new Set(['gmail.com', 'googlemail.com']);

/** Throwaway inbox services: an address there proves nothing about a person. */
export const THROWAWAY_EMAIL_DOMAINS = new Set([
  'mailinator.com', 'guerrillamail.com', 'guerrillamail.net', 'guerrillamail.org', 'sharklasers.com', 'grr.la',
  'temp-mail.org', 'tempmail.com', 'tempmail.net', 'temp-mail.io', '10minutemail.com', '10minutemail.net',
  'yopmail.com', 'yopmail.net', 'trashmail.com', 'getnada.com', 'dispostable.com', 'maildrop.cc', 'mintemail.com',
  'throwawaymail.com', 'fakeinbox.com', 'mohmal.com', 'emailondeck.com', 'tempail.com', 'moakt.com', 'mailnesia.com',
  'spamgourmet.com', 'burnermail.io', 'tempr.email', 'discard.email', 'mail.tm', 'mailpoof.com', 'inboxkitten.com',
]);

/** Lowercase; drop a `+tag`; for Gmail also drop dots and treat googlemail.com as gmail.com. Undefined when not an email. */
export function canonicalEmail(value: unknown): string | undefined {
  if (typeof value !== 'string') return undefined;
  const email = value.trim().toLowerCase();
  const at = email.lastIndexOf('@');
  if (at < 1 || at === email.length - 1 || /\s/.test(email)) return undefined;
  let local = email.slice(0, at), domain = email.slice(at + 1).replace(/\.+$/, '');
  local = local.split('+')[0];
  if (GMAIL.has(domain)) { local = local.replace(/\./g, ''); domain = 'gmail.com'; }
  if (!local || !/^[^\s@]+\.[^\s@]+$/.test(domain)) return undefined;
  return `${local}@${domain}`;
}

export function isThrowawayEmail(value: unknown): boolean {
  const canonical = canonicalEmail(value);
  if (!canonical) return false;
  const domain = canonical.slice(canonical.indexOf('@') + 1);
  return [...THROWAWAY_EMAIL_DOMAINS].some(d => domain === d || domain.endsWith(`.${d}`));
}

/** E.164 with the common Nigerian slip (`+2340…`) corrected. Undefined when not a phone number. */
export function canonicalPhone(value: unknown): string | undefined {
  if (typeof value !== 'string') return undefined;
  const typed = value.replace(/[\s().-]/g, '');
  const phone = /^\+2340\d{10}$/.test(typed) ? `+234${typed.slice(5)}` : typed;
  return /^\+[1-9]\d{7,14}$/.test(phone) ? phone : undefined;
}

export type ContactKind = 'EMAIL' | 'PHONE';
const digest = (v: string) => createHash('sha256').update(v).digest('hex');
/** Claim row id for a contact, or undefined when the value cannot be read. */
export function contactClaimId(kind: ContactKind, value: unknown): string | undefined {
  const canonical = kind === 'EMAIL' ? canonicalEmail(value) : canonicalPhone(value);
  return canonical ? `${kind}#${digest(canonical)}` : undefined;
}
/** Identity-number claims have bare ids; contact claims carry a prefix. Staff tools that count ID claims use this. */
export const isContactClaim = (row: { id?: string | null } | null | undefined) => /^(EMAIL|PHONE)#/.test(String(row?.id ?? ''));

export type ClaimResult = { ok: true; returning: boolean } | { ok: false; holder: string };

/**
 * Claims a contact for `userId`. A contact held by a closed or missing account passes to the new one, marked
 * `returning` so it does not collect sign-up offers a second time.
 */
export async function claimContact(client: any, kind: ContactKind, value: unknown, userId: string): Promise<ClaimResult | null> {
  const id = contactClaimId(kind, value);
  if (!id) return null;
  const now = new Date().toISOString();
  const created = await client.models.IdentityClaim.create({ id, userId, createdAt: now });
  if (!created.errors?.length && created.data) return { ok: true, returning: false };
  const current = await client.models.IdentityClaim.get({ id });
  if (current.errors?.length) throw new Error('CONTACT_CLAIM_LOOKUP_FAILED');
  if (!current.data) {
    const retry = await client.models.IdentityClaim.create({ id, userId, createdAt: now });
    if (!retry.errors?.length && retry.data) return { ok: true, returning: false };
    throw new Error('CONTACT_CLAIM_FAILED');
  }
  if (current.data.userId === userId) return { ok: true, returning: false };
  const holder = await client.models.User.get({ id: current.data.userId });
  if (holder.errors?.length) throw new Error('CONTACT_CLAIM_LOOKUP_FAILED');
  if (!holder.data || holder.data.accountStatus === 'CLOSED') {
    const moved = await client.models.IdentityClaim.update({ id, userId, createdAt: now });
    if (moved.errors?.length || !moved.data) throw new Error('CONTACT_CLAIM_FAILED');
    return { ok: true, returning: true };
  }
  return { ok: false, holder: current.data.userId };
}

/** Who holds a contact now, without claiming it. */
export async function contactHolder(client: any, kind: ContactKind, value: unknown): Promise<string | undefined> {
  const id = contactClaimId(kind, value);
  if (!id) return undefined;
  const current = await client.models.IdentityClaim.get({ id });
  if (current.errors?.length) throw new Error('CONTACT_CLAIM_LOOKUP_FAILED');
  if (!current.data) return undefined;
  const holder = await client.models.User.get({ id: current.data.userId });
  if (holder.errors?.length) throw new Error('CONTACT_CLAIM_LOOKUP_FAILED');
  return holder.data && holder.data.accountStatus !== 'CLOSED' ? current.data.userId : undefined;
}

type Row = Record<string, any>;

/**
 * New profile: claims its confirmed phone and email. Refuses when another live account holds either.
 *
 * `phoneMoved` answers whether the sign-in service now signs this number in to the caller, which means the number
 * has changed hands. The profile is then allowed, but the number stays with the old account in these records until
 * the new person has verified their own ID (number-recovery.ts settleNumberMove).
 */
export async function claimNewProfileContacts(client: any, sub: string, profile: Row, options: { phoneMoved?: () => Promise<boolean> } = {}): Promise<{ returning: boolean; phonePending?: boolean } | { inUse: ContactKind }> {
  let returning = false, phonePending = false;
  if (profile.isPhoneVerified === true) {
    const r = await claimContact(client, 'PHONE', profile.phoneNumber, sub);
    if (r && !r.ok) {
      if (!options.phoneMoved || !await options.phoneMoved()) return { inUse: 'PHONE' };
      phonePending = true;
    }
    returning ||= !!(r && r.ok && r.returning);
  }
  if (profile.isEmailVerified === true && profile.email) {
    const r = await claimContact(client, 'EMAIL', profile.email, sub);
    if (r && !r.ok) return { inUse: 'EMAIL' };
    returning ||= !!r?.returning;
  }
  return { returning, ...(phonePending ? { phonePending } : {}) };
}

/**
 * Existing profile, newly confirmed phone or email: claim it, or keep it off the profile when another live account
 * holds it. Returns the patch to save and whether a contact passed from a closed account.
 */
export async function claimRefreshedContacts(client: any, sub: string, profile: Row, patch: Row): Promise<{ patch: Row; returning: boolean; refused: ContactKind[] }> {
  const next = { ...patch }, refused: ContactKind[] = [];
  let returning = false;
  const phoneVerified = (next.isPhoneVerified ?? profile.isPhoneVerified) === true;
  if (phoneVerified && ('isPhoneVerified' in next || 'phoneNumber' in next)) {
    const r = await claimContact(client, 'PHONE', next.phoneNumber ?? profile.phoneNumber, sub);
    if (r && !r.ok) {
      refused.push('PHONE');
      delete next.phoneNumber;
      if (profile.isPhoneVerified === false) delete next.isPhoneVerified; else next.isPhoneVerified = false;
    } else returning ||= !!r?.returning;
  }
  const email = 'email' in next ? next.email : profile.email;
  const emailVerified = (next.isEmailVerified ?? profile.isEmailVerified) === true;
  if (email && emailVerified && ('email' in next || 'isEmailVerified' in next)) {
    const r = await claimContact(client, 'EMAIL', email, sub);
    if (r && !r.ok) {
      refused.push('EMAIL');
      delete next.email;
      if (profile.isEmailVerified === false || profile.isEmailVerified == null) delete next.isEmailVerified; else next.isEmailVerified = false;
    } else returning ||= !!r?.returning;
  }
  return { patch: next, returning, refused };
}
