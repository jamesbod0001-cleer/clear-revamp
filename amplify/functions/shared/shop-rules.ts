import { RULES } from './rules';

/**
 * Who may open a shop, and what a new seller may sell. A shop is open to anyone with a verified ID and a payout bank
 * account in their own name (owner, 14 Dec 2026): there is no wait for completed deals or a trust score, so a seller
 * can list on their first day. Until they have completed RULES.orders.newSellerDeals deals, one order from their shop
 * is capped at RULES.orders.newSellerOrderCapNgn, which bounds what a made-up shop could ask a buyer to pay in.
 * Pure functions; storefront-action reads the rows.
 */
export type ShopEligibility = { eligible: boolean; ninVerified: boolean; completedCount: number; trustScore: number; lostDisputes: number; missing: string[] };

export const NO_PAYOUT_BANK = 'Add a payout bank account in your own name';

export function shopEligibility(u: { kycTier?: string | null; completedCount?: number | null; trustScore?: number | null; lostDisputes?: number | null; accountStatus?: string | null }, hasBank: boolean | null): ShopEligibility {
  const ninVerified = u.kycTier === 'NIN' || u.kycTier === 'BUSINESS';
  const completedCount = u.completedCount ?? 0, trustScore = u.trustScore ?? 0, lostDisputes = u.lostDisputes ?? 0;
  const missing: string[] = [];
  if (!ninVerified) missing.push('Verify your NIN');
  // null: not looked up for this call (most shop actions do not need it).
  if (hasBank === false) missing.push(NO_PAYOUT_BANK);
  if (lostDisputes > 0) missing.push('No lost disputes');
  if (u.accountStatus === 'FROZEN') missing.push('Account is restricted');
  return { eligible: missing.length === 0, ninVerified, completedCount, trustScore, lostDisputes, missing };
}

/** A seller who has not yet completed enough deals for the order cap to lift. */
export const isNewSeller = (completedCount: number | null | undefined) => (Number(completedCount ?? 0) || 0) < RULES.orders.newSellerDeals;

/** The most one order's items may cost at this seller's shop: null when there is no cap. Delivery is not counted. */
export const shopOrderCap = (completedCount: number | null | undefined): number | null => isNewSeller(completedCount) ? RULES.orders.newSellerOrderCapNgn : null;

const naira = (n: number) => `₦${n.toLocaleString('en-NG')}`;
export const newSellerListingMessage = () => `While your shop is new, one item can cost at most ${naira(RULES.orders.newSellerOrderCapNgn)}. This lifts after ${RULES.orders.newSellerDeals} completed deals.`;
export const newSellerOrderMessage = () => `This shop is new on Cleer, so one order can be at most ${naira(RULES.orders.newSellerOrderCapNgn)} for now. Choose fewer items.`;
