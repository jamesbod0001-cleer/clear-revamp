import { fail } from './auth.utils';
import { cleanUserText } from './product-requests';
import { RULES } from './rules';

const DAY_MS = 86_400_000;

/** A shop's name as buyers see it: no phone numbers, links or handles, and 3 to 40 characters. */
export function cleanShopName(raw: unknown): string {
  const { nameMin, nameMax } = RULES.storefront;
  const typed = typeof raw === 'string' ? raw.normalize('NFKC').replace(/\s+/g, ' ').trim() : '';
  const name = cleanUserText(typed, 200);
  if (name.length < nameMin || name.length > nameMax) fail('INVALID_NAME', `Use a shop name of ${nameMin} to ${nameMax} letters, with no phone number or link.`);
  return name;
}

/**
 * Whether the name is really changing, and whether it may. Buyers know a shop by its name, so it changes at most once
 * every RULES.storefront.nameChangeDays days (owner, 14 Dec 2026). The first change is always allowed.
 */
export function nameChange(store: { name?: string | null; nameChangedAt?: string | null }, next: string, now: string): { changed: boolean; nextAllowedAt: string | null } {
  const last = Date.parse(store.nameChangedAt ?? '');
  const nextAllowedAt = Number.isFinite(last) ? new Date(last + RULES.storefront.nameChangeDays * DAY_MS).toISOString() : null;
  if (next === (store.name ?? '')) return { changed: false, nextAllowedAt };
  if (nextAllowedAt && Date.parse(now) < Date.parse(nextAllowedAt)) {
    const day = new Date(Date.parse(nextAllowedAt) + 3_600_000).toLocaleDateString('en-GB', { day: 'numeric', month: 'long', timeZone: 'UTC' });
    fail('NAME_CHANGE_WAIT', `You can change your shop name again on ${day}.`);
  }
  return { changed: true, nextAllowedAt: new Date(Date.parse(now) + RULES.storefront.nameChangeDays * DAY_MS).toISOString() };
}

/** An Instagram handle as typed, pasted with an @ or as a profile link. Empty clears it. */
export function instagramHandle(raw: unknown): string | null {
  if (raw == null || raw === '') return null;
  if (typeof raw !== 'string') fail('INVALID_INSTAGRAM', 'Enter your Instagram name, like kemihair.');
  const handle = (raw as string).trim().replace(/^https?:\/\/(?:www\.)?instagram\.com\//i, '').replace(/^@/, '').replace(/[/?#].*$/, '');
  if (!handle) return null;
  if (!/^[A-Za-z0-9._]{1,30}$/.test(handle)) fail('INVALID_INSTAGRAM', 'Enter your Instagram name, like kemihair.');
  return handle;
}
