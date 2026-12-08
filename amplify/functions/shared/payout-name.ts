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

/** Flutterwave's sandbox answers this one name for every account number, so it says nothing about who owns an account. */
export const SANDBOX_BANK_NAME = 'Ajadi Jackson';

/**
 * The bank's name for an account, as the name check should read it. On the sandbox only, the fixed sandbox answer is
 * replaced by the name saved with the account (`savedName`), so testing can run a deal to payout. Anywhere else, and
 * for any other answer, the bank's name is used as it is: live payouts are always checked against the real bank.
 */
export function bankNameToCheck(bankName: string, savedName: unknown, businessEnv: string | undefined = process.env.AMPLIFY_DATA_BUSINESS_ENV) {
  const saved = typeof savedName === 'string' ? savedName.trim() : '';
  return businessEnv === 'sandbox' && saved && sameNameText(bankName, SANDBOX_BANK_NAME) ? saved : bankName;
}

/** The name a saved account is checked by: what the bank said at payout if Cleer has it, else the name from adding it. */
export const destinationName = (d: any, businessEnv: string | undefined = process.env.AMPLIFY_DATA_BUSINESS_ENV) =>
  bankNameToCheck(String(d?.bankResolvedName ?? d?.accountName ?? ''), d?.accountName, businessEnv);
