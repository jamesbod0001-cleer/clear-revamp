import { nameMatchScore, businessNamesMatch, identityNamesMatch, sameNameText } from './name-match';

/**
 * The one rule for whose bank account a seller may be paid into: their verified name (legal name from NIN/BVN when
 * they have one, otherwise their profile name), or their verified business name for a business account. Used when an
 * account is added, when a deal is accepted and at payout, so a seller is never told "fine" early and held late.
 * `accepted` is a bank name staff accepted for this exact account (payout.acceptName).
 */
export function payoutNameVerdict(u: any, accountName: string, accepted?: string | null): { ok: boolean; score: number; expected: string } {
  const personal = `${u?.legalFirstName ?? u?.firstName ?? ''} ${u?.legalLastName ?? u?.lastName ?? ''}`.trim();
  if (accepted && sameNameText(accepted, accountName)) return { ok: true, score: 1, expected: personal };
  if (!u || !accountName.trim()) return { ok: false, score: 0, expected: personal };
  if (u.kycTier === 'BUSINESS') {
    return { ok: !!u.businessName && businessNamesMatch(u.businessName, accountName), score: u.businessName ? nameMatchScore(u.businessName, accountName) : 0, expected: u.businessName ?? '' };
  }
  return { ok: identityNamesMatch(accountName, u.legalFirstName ?? u.firstName ?? '', u.legalLastName ?? u.lastName ?? ''), score: nameMatchScore(personal, accountName), expected: personal };
}

/** The name a saved account is checked by: what the bank said at payout if Cleer has it, else the name from adding it. */
export const destinationName = (d: any) => String(d?.bankResolvedName ?? d?.accountName ?? '');
