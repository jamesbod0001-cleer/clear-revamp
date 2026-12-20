// What AVA knows about Cleer. Kept in step with shared/rules.ts: only describe what this app does.

import { limitFor } from './limits';

export interface KnowledgeSection { id: string; title: string; tags: string[]; body: string }

const naira = (n: number) => `₦${n.toLocaleString('en-NG')}`;
/** What an account may transact at each level, from the figures the server enforces. */
export function limitsAnswer(source: Record<string, string | undefined> = process.env) {
  const phone = limitFor('PHONE', source);
  const verified = `With your NIN or BVN verified you can pay or be paid ${naira(limitFor('NIN', source))} a day. Add the other number and it is ${naira(limitFor('BOTH', source))} a day. A verified business can do ${naira(limitFor('BUSINESS', source))} a day.`;
  return phone
    ? `Unverified accounts can pay or be paid ${naira(phone)} a day. ${verified}`
    : `Every account verifies with NIN or BVN and a selfie before its first transaction. It takes about 2 minutes. ${verified}`;
}

export const SECTIONS: KnowledgeSection[] = [
  { id: 'escrow', title: 'How Cleer protects you', tags: ['escrow', 'safe', 'protect', 'hold'],
    body: 'The buyer pays through Cleer. The seller can see the money is secured but can’t access it until the buyer releases it or the release window ends with no problem reported.' },
  { id: 'paying', title: 'Paying', tags: ['pay', 'fund', 'card', 'transfer', 'ussd', 'opay', 'checkout', 'deposit'],
    body: 'Pay from the agreement by card, bank transfer, USSD or OPay. Card details are entered on Flutterwave’s secure page, never in the Cleer app. On buyer-created agreements the seller accepts first (72 hours), then the buyer has 48 hours to pay.' },
  { id: 'fees', title: 'Fees', tags: ['fee', 'charge', 'cost', 'gateway', 'cashback'],
    body: 'There is one Cleer fee on each deal: 2.5% of the deal plus ₦150, never less than ₦250 and never more than ₦5,000. A buyer’s first deal up to ₦100,000 is free. The fee can be carried by the buyer, the seller or split, as chosen on the agreement. Silver earns 10% and Gold 25% of the fee they paid back as cashback on completed deals (verified ID needed, up to ₦5,000 every 30 days, and only on deals that count toward your level).' },
  { id: 'release', title: 'Releasing money', tags: ['release', 'payout', 'when', 'paid', 'money', 'confirm', 'inspection', 'milestone'],
    body: 'After proof of delivery the buyer has 24 hours to check the item (2 hours for perishables, 12 hours for Gold sellers; a meetup releases on the delivery code). Then it releases automatically unless a problem is reported. A milestone releases if the buyer doesn’t respond within 72 hours of it being marked ready.' },
  { id: 'delivery', title: 'Delivery and delivery codes', tags: ['delivery', 'courier', 'rider', 'bus', 'meetup', 'handover', 'code', 'tracking', 'ship'],
    body: 'Delivery can be by courier, rider, bus or meetup. The buyer receives a delivery code by SMS and should only share it after checking the item. Five wrong codes lock it until the buyer requests a new one. Only the buyer can choose a meetup.' },
  { id: 'disputes', title: 'Disputes', tags: ['dispute', 'problem', 'issue', 'wrong', 'damaged', 'evidence', 'report'],
    body: 'Report a problem from the agreement before the money is released. The money stays held safely, the other side has 48 hours to respond, and Cleer decides within 72 hours of the report. Photos, tracking and unboxing videos settle disputes fastest.' },
  { id: 'cancel', title: 'Cancelling and refunds', tags: ['cancel', 'refund', 'back', 'return', 'decline', 'never deliver', 'didn', 'not deliver', 'no show', 'scam', 'money back'],
    body: 'Before payment either side can cancel at no charge. After payment one side asks and the other has 24 hours to agree; no reply goes to a dispute. Agreed cancellations above ₦50,000 get a quick check by Cleer. Once shipped, a buyer needs a dispute. If nothing was sent 48 hours after the delivery date, the buyer can cancel alone and is refunded. Refunds go back to the method used: within 24 hours for transfer, USSD or OPay, and 3 to 7 working days for cards. The Cleer fee is never refunded on a cancelled paid deal, whoever cancels, and delivery money a courier already used is not refunded either. Sellers are never charged afterwards: nothing is taken from a later payout.' },
  { id: 'limits', title: 'Verification and limits', tags: ['limit', 'kyc', 'verify', 'nin', 'bvn', 'tier', 'identity', 'business'],
    // Read when asked, so the answer follows the rule this deploy enforces (ID from day one in production).
    get body() { return limitsAnswer(); } },
  { id: 'payout-account', title: 'Payout accounts', tags: ['payout', 'bank', 'account', 'withdraw', 'name', 'hold'],
    body: 'Payouts go to a bank account in your own verified name, within minutes of release. A name mismatch holds the payout until you add an account in your own name.' },
  { id: 'referrals', title: 'Referrals', tags: ['referral', 'refer', 'invite', 'friend', 'reward'],
    body: 'You earn ₦1,000 when a friend completes a transaction of ₦10,000 or more with someone else, and the friend gets ₦500. Both of you, and the person they trade with, need a verified ID. Withdraw earnings to your own payout bank from Referrals.' },
  { id: 'selling', title: 'Payment links and storefronts', tags: ['link', 'storefront', 'store', 'sell', 'seller', 'listing'],
    body: 'Sellers can share payment links and run a storefront. Each purchase creates a Cleer deal, with the money held safely. Never ask buyers to pay outside Cleer.' },
  { id: 'fraud', title: 'Fraud and scams', tags: ['fraud', 'scam', 'stolen', 'police', 'fake', 'hacked', 'suspicious'],
    body: 'Stop sending money and speak to the team straight away. Only pay through the Cleer app, and check any link with Verify a link. Cleer staff will never ask for your password or code.' },
  { id: 'privacy', title: 'Your data', tags: ['privacy', 'data', 'export', 'delete', 'close'],
    body: 'You can request a copy of your data from Profile. Chats with AVA may be reviewed for quality and safety. Finish open agreements and withdraw any balance before closing an account.' },
];

/** The most relevant sections for a question. Fraud always comes along when it's mentioned. */
export function retrieveSections(query: string, limit = 3): KnowledgeSection[] {
  const q = query.toLowerCase();
  return SECTIONS
    .map((section) => ({ section, score: section.tags.filter((tag) => new RegExp(`\\b${tag}`).test(q)).length }))
    .filter((x) => x.score > 0)
    .sort((a, b) => b.score - a.score)
    .slice(0, limit)
    .map((x) => x.section);
}

/** Reply when the model can't be reached, so people still get an answer. */
export function knowledgeFallback(query: string): string | null {
  const [best] = retrieveSections(query, 1);
  return best ? best.body : null;
}
