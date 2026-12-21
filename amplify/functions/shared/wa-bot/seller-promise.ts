import { RULES } from '../rules';

/** "2 hours", "30 minutes", "1 hour" from milliseconds. */
export function waitWords(ms: number): string {
  const min = Math.round(ms / 60_000);
  if (min < 60) return `${min} minute${min === 1 ? '' : 's'}`;
  const h = Math.round(min / 60);
  return `${h} hour${h === 1 ? '' : 's'}`;
}

/** When the seller is paid, from the release rules (CEO, 20 Dec 2026: lead with how fast sellers are paid). */
export function payoutTimeLine(): string {
  const r = RULES.release;
  const withCode = r.coolOffCodeMs === 0 ? 'the moment your buyer gives you the code' : `${waitWords(r.coolOffCodeMs)} after your buyer gives you the code`;
  return `You’re paid ${withCode}. If they release without the code, it’s sent ${waitWords(r.coolOffMs)} later.`;
}

/** The three seller promises, as short lines for WhatsApp. "Buyer pays the fee" is the default for a new deal. */
export function sellerPromiseLines(): string[] {
  return [
    '✅ Selling on Cleer is free. Your buyer pays the small Cleer fee.',
    `⚡ ${payoutTimeLine()}`,
    '🛡️ No fake alerts: Cleer only says *paid* when the bank has confirmed the money.',
  ];
}

const naira = (n: number) => `₦${Math.round(n).toLocaleString('en-NG')}`;

/**
 * Seller brings seller (CEO, 20 Dec 2026). It rides on the referral reward that already exists
 * (log-agreement-status qualifyReferral): paid when the invited person finishes a first deal of the minimum or more,
 * buying or selling, with both people ID-checked. Cash, because a seller pays no Cleer fee by default.
 */
export function inviteSellerOption() {
  return { id: 'wa_sh_invite', title: 'Invite a seller', description: `You get ${naira(RULES.referral.reward)} after their first sale` };
}

export function inviteSellerMessages(link: string): { text: string }[] {
  const r = RULES.referral;
  return [
    { text: [`*Invite a seller*`,
      `When a seller joins with your link and finishes their first sale of ${naira(r.minTransaction)} or more, you get ${naira(r.reward)} and they get ${naira(r.friendDiscount)}.`,
      'Both of you need your ID checked. Withdraw it from Referrals in the app.', '',
      'Forward the next message to sellers you know.'].join('\n') },
    { text: [`I sell with Cleer now 👌`,
      'Selling is free, I’m paid the moment my buyer gives me the code, and no more fake alerts.',
      `Join with my link and get ${naira(r.friendDiscount)} after your first sale: ${link}`].join('\n') },
  ];
}
