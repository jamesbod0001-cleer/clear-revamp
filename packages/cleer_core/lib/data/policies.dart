// v6 · F8 plain-English policies. GENERATED from the approved prototype copy; numbers must match CleerRules.
// Keep in sync with design_handoff_cleer_app/README.md §4.

class PolicySection {
  const PolicySection(this.heading, {this.body, this.bullets = const []});
  final String heading;
  final String? body;
  final List<String> bullets;
}

class PolicyDoc {
  const PolicyDoc(this.key, this.title, this.summary, this.updated, this.minutes, this.sections);
  final String key, title, summary, updated;
  final int minutes;
  final List<PolicySection> sections;
}

const policyGroups = <(String, List<String>)>[
  ('Using Cleer', ['tos', 'fees', 'verify', 'prohibited']),
  ('Money & disputes', ['escrow', 'dispute', 'refunds', 'delivery']),
  ('Selling & growth', ['links', 'levels', 'referral']),
  ('Your data', ['privacy', 'security']),
];

const policies = <String, PolicyDoc>{
  'tos': PolicyDoc('tos', 'Terms of service', 'How escrow, fees and releases work', '30 Oct 2026', 4, [
    PolicySection('What Cleer does', body: 'Cleer is an escrow service for buying, selling and paying for work in Nigeria. The payer’s money is held by Cleer, not the other party, until the agreed conditions are met.'),
    PolicySection('Who can use Cleer', body: 'You must be 18 or older and sign up with your own phone number and NIN or BVN, whichever you prefer. One person, one account.'),
    PolicySection('How an agreement works', bullets: ['One side creates an agreement with the item or service, price and delivery method.', 'The payer funds it by card, bank transfer, USSD or OPay. The other side can see the money is secured but can’t touch it.', 'The payer releases funds once satisfied. For goods, funds release automatically 24h after delivery if no issue is reported.', 'For services paid in milestones, each milestone is released on its own.']),
    PolicySection('Cancelling', body: 'Nobody pays until both sides agree. If you start the agreement, the seller accepts first, then you have 48 hours to pay. Either side can cancel before payment and nothing is charged. After payment, ask the other side to cancel: they have 24 hours to reply, or Cleer decides. Once the item is on its way, report a problem instead. Agreed cancellations over ₦50,000 are checked by our team before the refund.'),
    PolicySection('Our role', body: 'Cleer holds funds and decides disputes based on evidence. We don’t own, inspect or guarantee the goods or work being traded.'),
    PolicySection('Closing your account', body: 'You can close your account from Profile once all your agreements are finished. We keep transaction records as Nigerian law requires.'),
  ]),
  'fees': PolicyDoc('fees', 'Fees', '2% gateway fee · Cleer fee free for now', '1 Oct 2026', 1, [
    PolicySection('What you pay', bullets: ['A 2% payment gateway fee (Flutterwave) on each funded agreement.', 'Cleer’s own service fee is free for now.', 'No fees to sign up, receive payouts or create payment links.', 'Silver and Gold members get 10–25% of fees back as cashback.']),
    PolicySection('Who pays', body: 'You choose on the review step: you pay, split it 50/50, or the other party pays. Both sides see the fee before any money moves.'),
    PolicySection('Refunds and fees', body: 'Our payment processor keeps the 2% payment fee, so it isn’t refunded when a paid deal is cancelled, whoever cancels and whatever the reason. Delivery money a courier has already used isn’t refunded either. Everything else you paid comes back to you, and nothing is charged to anyone afterwards.'),
  ]),
  'verify': PolicyDoc('verify', 'Verification & limits', 'Phone, ID, bank and CAC checks', '30 Oct 2026', 2, [
    PolicySection('Your account limit', bullets: ['Phone only (accounts opened before ID was required): up to ₦50,000 in total until you verify.', 'ID verified (NIN or BVN + selfie, done at sign-up for every new account): ₦1,000,000 account limit, plus the Verified badge.', 'Registered business (CAC, BN or RC): ₦20,000,000 account limit, the Registered business badge and payouts to a business account.']),
    PolicySection('Identity', body: 'Every account is tied to your NIN or BVN at sign-up. Your legal name comes from NIMC or NIBSS and can’t be edited in the app. If it changes, update NIMC first and we’ll refresh it.'),
    PolicySection('Payout bank', body: 'Payouts only go to a bank account in your own name. Reordered names are fine; other mismatches are blocked. Changing your payout bank needs a selfie check, and a new bank has a 24-hour payout hold.'),
    PolicySection('Business verification', body: 'A verified director or proprietor submits the CAC number and certificate. We check it live with the CAC registry.'),
    PolicySection('Living outside Nigeria', bullets: ['Sign up with a foreign number and email. Codes come by WhatsApp or email, never SMS.', 'You still verify with your NIN or BVN and a selfie.', 'Instead of a Nigerian SMS check, send ₦50 from a Nigerian bank account in your name. We refund it straight away.', 'Your account limit is ₦1,000,000, or ₦20,000,000 with CAC. The first payout to a new bank is held for 24h.', 'Face ID or fingerprint is required for log-in and releases.']),
  ]),
  'prohibited': PolicyDoc('prohibited', 'Prohibited items', 'What can’t be traded on Cleer', '30 Oct 2026', 1, [
    PolicySection('Not allowed', bullets: ['Weapons, ammunition and explosives', 'Illegal drugs and unlicensed medicines', 'Counterfeit, stolen or smuggled goods', 'Crypto, gift cards, FX and other money-like items', 'Gambling, adult content and anything illegal in Nigeria']),
    PolicySection('What happens', body: 'Agreements for prohibited items are cancelled and refunded to the payer. Repeated attempts can lead to account closure and a report to the authorities.'),
  ]),
  'escrow': PolicyDoc('escrow', 'How escrow & release work', 'When money moves and why', '2 Oct 2026', 2, [
    PolicySection('While funds are held', body: 'Your money sits in escrow. The other side can see it’s secured but can’t withdraw it.'),
    PolicySection('Releasing', body: 'Tap “Release funds” once you’ve checked the item or work. The seller is paid to their verified bank in minutes.'),
    PolicySection('Inspection windows', bullets: ['In person: released the moment you give your handover code. Check the item first.', 'Perishables (food, cakes, flowers, fresh produce): 2 hours.', 'Everything else delivered by courier, rider or bus park: 24 hours.']),
    PolicySection('Reminders', body: 'For 24h windows we remind you by push and SMS when 12h, 4h and 1h are left; for perishables, at 1h and 15m. After the window closes, release can’t be reversed.'),
    PolicySection('Automatic release (goods)', body: 'You have 24h after delivery to inspect (2h for perishables). If you don’t report an issue in that time, funds release automatically. Sellers at Gold level and above get a 12h window. Cleer can pause a release when delivery proof is weak.'),
    PolicySection('Handover codes', body: 'Only share your 4-digit handover code once the item is in your hands. Entering it confirms delivery and starts the 24h check.'),
  ]),
  'dispute': PolicyDoc('dispute', 'Dispute policy', '48h to respond · decision within 72h', '14 Sep 2026', 2, [
    PolicySection('Reporting a problem', body: 'Tap “Report issue” on the agreement within 24h of delivery (2h for perishables). In-person handovers can’t be disputed after you give your code, except for hidden faults or fraud. Add photos and, if you have one, an unboxing video. Funds stay locked from that moment.'),
    PolicySection('Timeline', bullets: ['The other party has 48h to respond with their side.', 'Cleer decides within 72h of the report.', 'If one side doesn’t respond or sends no evidence, we usually rule for the other side.']),
    PolicySection('Possible outcomes', bullets: ['Full release to the seller', 'Full refund to the buyer, usually after the item is returned', 'Partial refund, for example when only part of an order arrived']),
    PolicySection('Returns', body: 'If a return is needed, the buyer uploads the return waybill and the seller confirms receipt with a photo before the refund.'),
  ]),
  'refunds': PolicyDoc('refunds', 'Refunds & returns', 'Where and how fast your money comes back', '5 Oct 2026', 1, [
    PolicySection('Timelines', bullets: ['Bank transfer, USSD or OPay: within 24h of the decision.', 'Card: 3–7 working days, depending on your bank.']),
    PolicySection('Where refunds go', body: 'Refunds always go back to the method you paid with.'),
    PolicySection('Payment fee', body: 'When a paid deal is cancelled you get back what you paid minus the 2% payment fee, and minus any delivery money a courier has already used. This is the same whoever cancels.'),
    PolicySection('Didn’t arrive', body: 'If nothing is sent by the agreed delivery date (or 5 days after payment if no date was set), you can cancel 48 hours later and get your money back, less the 2% payment fee.'),
    PolicySection('Partial refunds', body: 'When part of an order was delivered, the agreed amount goes to the seller and the rest comes back to you.'),
  ]),
  'delivery': PolicyDoc('delivery', 'Delivery & evidence', 'Courier, rider, bus park and in person', '30 Oct 2026', 2, [
    PolicySection('Delivery methods', bullets: ['Courier: live tracking from GIG, Kwik and other partners.', 'Rider: the rider gets an SMS link, no app needed.', 'Bus park: the buyer collects from the park.', 'In person: meet at a public place, check the item, then give your handover code. Funds release instantly, so there’s no inspection window afterwards.']),
    PolicySection('Trusted person on the ground', body: 'If you’re abroad, name someone in Nigeria to receive and check a delivery. They get an SMS link, check the item, then give the rider your handover code. They can report a problem with photos, and can release the money only if you allow it. They only ever see that one delivery.'),
    PolicySection('Evidence that protects you', body: 'A handover code, courier tracking, a park photo or an unboxing video settles disputes fastest. For bus park pickups, film yourself opening the parcel at the park; without it, a person reviews the case, which usually takes 72h.'),
  ]),
  'links': PolicyDoc('links', 'Payment links & storefronts', 'Selling through cleerpayments.com', '30 Oct 2026', 1, [
    PolicySection('How they work', body: 'Payment links and your cleerpayments.com storefront let buyers pay you from Instagram, WhatsApp, a website or ads. Every payment goes into escrow, the same as a normal agreement.'),
    PolicySection('Your responsibilities', bullets: ['Describe items honestly with your own photos.', 'Keep prices and stock up to date.', 'Only list items you’re allowed to sell.']),
    PolicySection('Link safety', body: 'Real Cleer links start with cleerpayments.com. Buyers can paste any link into “Verify a link” to check it.'),
  ]),
  'levels': PolicyDoc('levels', 'Seller badge & Cleer Levels', 'How levels and badges are earned and lost', '30 Oct 2026', 2, [
    PolicySection('Levels', bullets: ['Bronze · 1+ completed transaction: buyer protection and standard support.', 'Silver · 25+ completed, 0 lost disputes: standard 24h auto-release, 10% fee cashback, Silver badge.', 'Gold · 50+ completed, ID verified: 12h auto-release, 25% fee cashback, priority support, featured storefront.', 'Platinum · 200+ completed, business verified: lowest fees, a dedicated account manager, same-day dispute decisions.']),
    PolicySection('Badges', body: 'Your Verified or Registered business badge, level and trust score show on your profile, payment links and storefront.'),
    PolicySection('Losing a badge', body: 'Lost disputes, prohibited items or signs of fraud can lower your level or remove your badge. Your trust score is tied to your NIN or BVN, so it can’t be reset with a new account.'),
  ]),
  'referral': PolicyDoc('referral', 'Referral terms', 'Earn ₦1,000 per friend', '20 Oct 2026', 1, [
    PolicySection('How it works', bullets: ['Share your code or link.', 'Your friend gets ₦500 off their first transaction fee.', 'You get ₦1,000 when they complete a transaction of ₦10,000 or more.']),
    PolicySection('Rules', body: 'Bonuses are paid automatically to your payout bank. Self-referrals and duplicate accounts are rejected.'),
  ]),
  'privacy': PolicyDoc('privacy', 'Privacy policy', 'NDPA-compliant · we never sell your data', '30 Oct 2026', 2, [
    PolicySection('What we collect', body: 'Your NIN or BVN, selfie, phone number, email, payout bank, transactions, chats and device details.'),
    PolicySection('Why', body: 'To verify who you are, move money safely, settle disputes, prevent fraud and meet legal requirements.'),
    PolicySection('Who sees what', body: 'Other users only see your first name, last initial, trust score and verification badge. Never your NIN, BVN, phone or bank details. We share data only with payment, verification and delivery partners where needed, or when the law requires it.'),
    PolicySection('Your rights', body: 'Under the Nigeria Data Protection Act you can download your data, correct it or ask us to delete it, except records we must keep by law. Use Data & privacy in Profile.'),
    PolicySection('Analytics', body: 'Anonymous usage analytics help us improve Cleer. You can turn them off in Data & privacy.'),
  ]),
  'security': PolicyDoc('security', 'Account security', 'How we keep your money safe', '11 Oct 2026', 1, [
    PolicySection('What we do', bullets: ['A selfie check before payout bank changes.', 'A 24-hour hold on payouts to a new bank.', 'An alert when a new device signs in.', 'If we suspect a takeover, we freeze the account, sign out all devices and ask for a selfie check.']),
    PolicySection('What you should do', body: 'Never share your password, SMS codes or handover code with anyone, including people claiming to be Cleer. Cleer staff will never ask for them.'),
  ]),
};

/// The lawyer's final wording for the Terms of Service and Privacy Policy pages (boards Legal-Terms, Legal-Privacy).
/// One entry per numbered section, in the page's order (six each). Empty until counsel signs it off: until
/// then each page shows a notice, the plain "In short" summary of what the app already does, and the
/// section headings with "Final wording to follow".
class LegalText {
  const LegalText({this.sections = const [], this.updated});
  final List<String> sections;
  final String? updated;
  bool get isFinal => sections.isNotEmpty && updated != null;
}

const legalSectionCount = 6;

const legalTexts = <String, LegalText>{
  'tos': LegalText(),
  'privacy': LegalText(),
};
