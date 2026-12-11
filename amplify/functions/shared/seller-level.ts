/**
 * A person's Cleer level, from the figures on their account. Pure and import-free, so the public shop page can show
 * the same level the account really holds (not one guessed from the number of deals).
 */
export function computeLevel(u: any): 'BRONZE' | 'SILVER' | 'GOLD' | 'PLATINUM' | null {
  const c = u.completedCount ?? 0, lost = u.lostDisputes ?? 0, tier = u.kycTier ?? 'PHONE';
  if (c < 1) return null;
  if (c >= 200 && tier === 'BUSINESS') return 'PLATINUM';
  if (c >= 50 && tier !== 'PHONE') return 'GOLD';
  if (c >= 25 && lost === 0) return 'SILVER';
  return 'BRONZE';
}
