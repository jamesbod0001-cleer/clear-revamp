import { publicSeller } from './public-seller';
import { usersWithReferralCode } from './referral-code';

/**
 * Referral-Landing: who an invite link is from, as a signed-out visitor may see it before signing up. Only what the
 * person already shows in public elsewhere: first name and last initial, trust score, completed deals, and whether
 * their ID is verified. Never a phone number, an email or an account id.
 *
 * A code nobody holds, or whose holder's account is frozen or closed, is "not found": the page then invites without
 * naming anyone, and no reward is promised on a dead code.
 */
export async function referrerView(client: any, code: unknown) {
  const c = typeof code === 'string' ? code.trim().toUpperCase() : '';
  if (!/^[A-Z0-9]{4,25}$/.test(c)) return { found: false };
  const holders = (await usersWithReferralCode(client, c)).filter((u: any) => !['FROZEN', 'CLOSED'].includes(u.accountStatus ?? ''));
  // A code belongs to one person. Anything else is not shown as anyone's.
  if (holders.length !== 1) return { found: false };
  const seller = publicSeller(holders[0]);
  if (!seller) return { found: false };
  return { found: true, name: seller.name, verified: seller.verified, trust: seller.trust, completed: seller.completed };
}
