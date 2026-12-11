/** How one person sees another on Cleer: first name and last initial ("Chinedu E."), never the full surname. */
export function publicName(u: { firstName?: string | null; lastName?: string | null } | null | undefined): string | null {
  const first = (u?.firstName ?? '').trim();
  if (!first || first === 'Pending') return null;
  const last = (u?.lastName ?? '').trim();
  return last && last !== 'Verification' ? `${first} ${last[0].toUpperCase()}.` : first;
}
