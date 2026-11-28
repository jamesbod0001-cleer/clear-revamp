import { BOOST } from './rules';
import { spendRewardsOnBoost } from './referral-money';

const fail = (code: string, msg?: string): never => { const e = new Error(msg ? `${code}|${msg}` : code); e.name = code; throw e; };

export async function boostInfo(client: any, sub: string) {
  const { data: me } = await client.models.User.get({ id: sub });
  return { price: BOOST.price, days: BOOST.days, balance: me?.referralBalance ?? 0 };
}

/** Owner only: boost one listing for 7 days from the rewards balance. */
export async function boostListing(client: any, sub: string, store: any, listingId: unknown, nowMs = Date.now()) {
  if (!store || store.status !== 'LIVE') fail('UNAVAILABLE', 'Your shop must be live to boost a product.');
  const { data: l } = await client.models.Listing.get({ id: String(listingId ?? '') });
  if (!l || l.ownerId !== sub || l.storefrontId !== store.id) fail('NOT_FOUND');
  if (l.active === false || (l.stock != null && l.stock <= 0)) fail('UNAVAILABLE', 'Boost a product that is on sale and in stock.');
  const now = new Date(nowMs).toISOString();
  if (l.boostedUntil && l.boostedUntil > now) fail('ALREADY_BOOSTED', 'This product is already boosted.');
  const { data: me } = await client.models.User.get({ id: sub });
  if ((me?.referralBalance ?? 0) < BOOST.price) fail('NOT_ENOUGH_BALANCE', `A boost costs ₦${BOOST.price.toLocaleString('en-NG')} from your Cleer rewards balance.`);
  const endsAt = new Date(nowMs + BOOST.days * 86_400_000).toISOString();
  const ok = await spendRewardsOnBoost(client, { id: `BOOST-${l.id}-${nowMs}`, listingId: l.id, storefrontId: store.id, ownerId: sub, amount: BOOST.price, startsAt: now, endsAt, createdAt: now });
  if (!ok) fail('TRY_AGAIN', 'Your balance or the product changed. Check and try again.');
  return { boostedUntil: endsAt };
}

/** Sponsored results first, at most BOOST.maxPerSearch, keeping each group's order. Only rows that already matched. */
export function withSponsored<T extends { boostedUntil?: string | null }>(rows: T[], nowMs = Date.now()): (T & { sponsored: boolean })[] {
  const now = new Date(nowMs).toISOString();
  const sponsored = rows.filter(r => r.boostedUntil && r.boostedUntil > now).slice(0, BOOST.maxPerSearch);
  const ids = new Set(sponsored);
  return [...sponsored.map(r => ({ ...r, sponsored: true })), ...rows.filter(r => !ids.has(r)).map(r => ({ ...r, sponsored: false }))];
}
