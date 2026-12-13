import { shownRating } from './rating-summary';
import { computeLevel } from './seller-level';
export const sellerMayAcceptOrders = (user: any) => !!user &&
  !['FROZEN', 'CLOSED', 'PAUSED', 'SUSPENDED'].includes(user.accountStatus);

export function publicSeller(user: any) {
  if (!user) return null;
  const active = sellerMayAcceptOrders(user);
  const level = !active ? 'UNVERIFIED' : user.kycTier === 'BUSINESS' ? 'BUSINESS'
    : user.kycTier === 'NIN' ? 'NIN' : user.isPhoneVerified === true ? 'PHONE' : 'UNVERIFIED';
  const first = user.legalFirstName ?? user.firstName ?? '';
  const last = (user.legalLastName ?? user.lastName ?? '').slice(0, 1);
  return {
    active, level, verified: level === 'NIN' || level === 'BUSINESS',
    name: first === 'Pending' && last === 'V' ? '' : [first, last && `${last}.`].filter(Boolean).join(' '),
    business: level === 'BUSINESS' ? user.businessName ?? null : null,
    completed: active ? user.completedCount ?? 0 : 0,
    // The level the account holds, with every condition applied (lost disputes, ID, business). The shop badge
    // shows this, never a level worked out from the number of deals alone.
    sellerLevel: active ? computeLevel(user) : null,
    trust: active ? user.trustScore ?? null : null,
    ...(active ? shownRating(user) : { rating: null, ratings: 0 }),
  };
}
