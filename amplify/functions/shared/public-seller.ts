import { shownRating } from './rating-summary';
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
    trust: active ? user.trustScore ?? null : null,
    ...(active ? shownRating(user) : { rating: null, ratings: 0 }),
  };
}
