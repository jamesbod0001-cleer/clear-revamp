/**
 * Who may collect money or a free deal that Cleer pays for. One person must not collect many times with many
 * accounts, so Cleer-paid rewards need a person that only one account can be: a verified NIN/BVN (one identity,
 * one account, see identity-policy.ts) and a phone confirmed by code.
 */
type Row = Record<string, any> | null | undefined;

const DAY = 86_400_000;
export const REWARD_RULES = {
  /** A referral code can be attached only this long after sign-up, and only before the first completed deal. */
  referralBindDays: 7,
  /** Paid referral rewards one person can earn in 30 days before the rest wait for staff. */
  referralRewardsPer30Days: 20,
  /** A completed deal counts toward a level only when its item is worth at least this much. */
  levelCountMinItem: 2_000,
  /** Completed deals between the same two people that count toward a level (and cashback) each year. */
  levelCountsPerPartnerPerYear: 3,
  /** Most fee cashback one person can earn in 30 days. */
  cashbackPer30DaysNgn: 5_000,
};

export function accountActive(u: Row, now = Date.now()): boolean {
  if (!u) return false;
  if (u.accountStatus === 'FROZEN' || u.accountStatus === 'CLOSED') return false;
  return !(u.suspendedUntil && Date.parse(u.suspendedUntil) > now);
}

/** Confirmed phone, verified identity, account in good standing. */
export function rewardReady(u: Row, now = Date.now()): boolean {
  return !!u && u.isPhoneVerified === true && (u.kycTier === 'NIN' || u.kycTier === 'BUSINESS') && accountActive(u, now);
}

/** Two accounts on one phone install. The id comes from the app, so this only catches the careless. */
export function sameDevice(a: Row, b: Row): boolean {
  return !!a?.deviceInstallationHash && a.deviceInstallationHash === b?.deviceInstallationHash;
}

/**
 * Why a referral cannot pay yet, or null when it can. A referral that cannot pay stays open for a later deal.
 * `partner` is the other person in the friend's qualifying deal: a real, separate, verified person, so one gamer
 * cannot invite their own accounts and trade between them (a ring on one invite code is refused too).
 */
export function referralBlock(referee: Row, referrer: Row, now = Date.now(), partner?: Row): string | null {
  if (!referee || !referrer) return 'MISSING_ACCOUNT';
  if (referee.id === referrer.id) return 'SELF';
  if (!rewardReady(referee, now)) return 'FRIEND_NOT_VERIFIED';
  if (!rewardReady(referrer, now)) return 'REFERRER_NOT_VERIFIED';
  if (sameDevice(referee, referrer)) return 'SAME_DEVICE';
  if (partner !== undefined) {
    if (!partner || partner.id === referrer.id) return 'PARTNER_IS_REFERRER';
    if (!rewardReady(partner, now)) return 'PARTNER_NOT_VERIFIED';
    if (sameDevice(partner, referee) || sameDevice(partner, referrer)) return 'PARTNER_SAME_DEVICE';
    if (partner.referredByCode && partner.referredByCode === referee.referredByCode) return 'PARTNER_SAME_INVITE';
  }
  return null;
}

/** Cashback only for a verified person, on a deal with someone who is not on the same phone install. */
export function cashbackBlock(me: Row, partner: Row, now = Date.now()): string | null {
  if (!rewardReady(me, now)) return 'NOT_VERIFIED';
  if (!partner) return 'MISSING_PARTNER';
  if (sameDevice(me, partner)) return 'SAME_DEVICE';
  return null;
}

/** A referral code may be attached only to a new account that has not traded yet and is not a returning contact. */
export function mayBindReferral(me: Row, now = Date.now()): boolean {
  if (!me || me.returningContact === true || (me.completedCount ?? 0) > 0) return false;
  const created = Date.parse(me.createdAt ?? '');
  return Number.isFinite(created) && now - created <= REWARD_RULES.referralBindDays * DAY;
}

/** Withdrawing rewards: the same person test, plus the first-payout hold. */
export function withdrawBlock(me: Row, now = Date.now()): string | null {
  if (!accountActive(me, now)) return 'ACCOUNT_RESTRICTED';
  if (me!.isPhoneVerified !== true) return 'PHONE_NOT_VERIFIED';
  if (me!.kycTier !== 'NIN' && me!.kycTier !== 'BUSINESS') return 'IDENTITY_REQUIRED';
  if (me!.firstPayoutHoldUntil && Date.parse(me!.firstPayoutHoldUntil) > now) return 'PAYOUT_HOLD';
  return null;
}

/** Paid referral rewards this referrer earned in the last 30 days. */
export function paidInLast30Days(refs: Row[], now = Date.now()): number {
  return refs.filter(r => r?.status === 'PAID' && Date.parse(r.updatedAt ?? r.createdAt ?? '') > now - 30 * DAY).length;
}
