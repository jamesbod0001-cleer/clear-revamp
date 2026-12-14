import { publicSeller } from './public-seller';

/**
 * "Can buyers find you?" on the owner's shop: everything that keeps the shop out of Find a product, in the order
 * the seller should fix it. The same conditions search itself applies (shared/nearby-storefronts.ts).
 */
export type FindIssue = 'PAUSED' | 'NOT_VERIFIED' | 'NO_BANK' | 'LOST_DISPUTE' | 'SEARCH_OFF' | 'NO_AREA' | 'NO_PRODUCT';

export function shopFindability(store: { status?: string | null; city?: string | null; geoCell?: string | null },
  owner: { kycTier?: string | null; accountStatus?: string | null; lostDisputes?: number | null; privacyStorefrontSearch?: boolean | null } | null | undefined,
  listings: { active?: boolean | null; stock?: number | null }[], hasBank: boolean): { findable: boolean; issues: FindIssue[] } {
  const issues: FindIssue[] = [];
  if (store.status !== 'LIVE') issues.push('PAUSED');
  if (!publicSeller(owner)?.verified) issues.push('NOT_VERIFIED');
  if (!hasBank) issues.push('NO_BANK');
  if ((owner?.lostDisputes ?? 0) > 0) issues.push('LOST_DISPUTE');
  if (owner?.privacyStorefrontSearch === false) issues.push('SEARCH_OFF');
  // Without a city or a place on the map, no buyer's search reaches the shop.
  if (!(store.city ?? '').trim() && !store.geoCell) issues.push('NO_AREA');
  if (!listings.some(listing => listing.active === true && (listing.stock == null || listing.stock > 0))) issues.push('NO_PRODUCT');
  return { findable: issues.length === 0, issues };
}
