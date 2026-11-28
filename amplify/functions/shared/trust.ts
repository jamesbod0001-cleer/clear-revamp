/** Trust 0..100. Shown in the app, gates storefronts (≥ 60). */
export function computeTrust(u: any) {
  const completed = u.completedCount ?? 0;
  let t = 40 + Math.min(40, completed * 4);
  if (u.kycTier === 'NIN' || u.kycTier === 'BUSINESS') t += 10;
  if (u.kycTier === 'BUSINESS') t += 5;
  if (u.isEmailVerified) t += 5;
  t -= 20 * (u.lostDisputes ?? 0);
  return Math.max(0, Math.min(100, t));
}
export function computeLevel(u: any) {
  const c = u.completedCount ?? 0, lost = u.lostDisputes ?? 0, tier = u.kycTier ?? 'PHONE';
  if (c >= 200 && tier === 'BUSINESS') return 'PLATINUM';
  if (c >= 50 && tier !== 'PHONE') return 'GOLD';
  if (c >= 25 && lost === 0) return 'SILVER';
  return 'BRONZE';
}

/** Recompute + persist trust/level for one user (call after any input changes). */
export async function refreshTrust(client: any, userId: string, patch: Record<string, any> = {}, requireSave = false) {
  const { data: u, errors } = await client.models.User.get({ id: userId });
  if (errors?.length) throw new Error('User trust profile could not be read');
  if (!u) {
    if (requireSave) throw new Error('User trust profile is unavailable');
    return;
  }
  const next = { ...u, ...patch };
  const saved = await client.models.User.update({ id: userId, ...patch, trustScore: computeTrust(next), level: computeLevel(next) });
  if (requireSave && (saved.errors?.length || !saved.data?.id)) throw new Error('User trust profile could not be saved');
}
