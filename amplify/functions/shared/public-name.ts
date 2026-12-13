/** How one person sees another on Cleer: first name and last initial ("Chinedu E."), never the full surname. */
export function publicName(u: { firstName?: string | null; lastName?: string | null } | null | undefined): string | null {
  const first = (u?.firstName ?? '').trim();
  if (!first || first === 'Pending') return null;
  const last = (u?.lastName ?? '').trim();
  return last && last !== 'Verification' ? `${first} ${last[0].toUpperCase()}.` : first;
}

/** A person's first name for someone else to read, or null while it is still the sign-up placeholder ("Pending"). */
export function publicFirstName(u: { firstName?: string | null } | null | undefined): string | null {
  const first = (u?.firstName ?? '').trim();
  return first && first !== 'Pending' ? first : null;
}
