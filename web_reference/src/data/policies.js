// GENERATED from the prototype copy (v6). Mirrors packages/cleer_core/lib/data/policies.dart
export const POLICY_GROUPS = [['Using Cleer', ['tos', 'fees', 'verify', 'prohibited']], ['Money & disputes', ['escrow', 'dispute', 'refunds', 'delivery']], ['Selling & growth', ['links', 'levels', 'referral']], ['Your data', ['privacy', 'security']]];
export const POLICIES = {
 "tos": [
  "Terms of service",
  "How escrow, fees and releases work",
  "30 Oct 2026",
  4,
  [
   [
    "What Cleer does",
    "Cleer is an escrow service for buying, selling and paying for work in Nigeria. The payer’s money is held by Cleer, not the other party, until the agreed conditions are met."
   ],
   [
    "Who can use Cleer",
    "You must be 18 or older and sign up with your own phone number and NIN or BVN, whichever you prefer. One person, one account."
   ],
   [
    "How an agreement works",
    null,
    [
     "One side creates an agreement with the item or service, price and delivery method.",
     "The payer funds it by card, bank transfer, USSD or OPay. The other side can see the money is secured but can’t touch it.",
     "The payer releases funds once satisfied. For goods, funds release automatically 24h after delivery if no issue is reported.",
     "For services paid in milestones, each milestone is released on its own."
    ]
   ],
   [
    "Cancelling",
    "Nobody pays until both sides agree. If you start the agreement, the seller accepts first, then you have 48 hours to pay. Either side can cancel before payment and nothing is charged. After payment, ask the other side to cancel: they have 24 hours to reply, or Cleer decides. Once the item is on its way, report a problem instead. Agreed cancellations over ₦50,000 are checked by our team before the refund."
   ],
   [
    "Our role",
    "Cleer holds funds and decides disputes based on evidence. We don’t own, inspect or guarantee the goods or work being traded."
   ],
   [
    "Closing your account",
    "You can close your account from Profile once all your agreements are finished. We keep transaction records as Nigerian law requires."
   ]
  ]
 ],
 "fees": [
  "Fees",
  "2% gateway fee · Cleer fee free for now",
  "1 Oct 2026",
  1,
  [
   [
    "What you pay",
    null,
    [
     "A 2% payment gateway fee (Flutterwave) on each funded agreement.",
     "Cleer’s own service fee is free for now.",
     "No fees to sign up, receive payouts or create payment links.",
     "Silver and Gold members get 10–25% of fees back as cashback."
    ]
   ],
   [
    "Who pays",
    "You choose on the review step: you pay, split it 50/50, or the other party pays. Both sides see the fee before any money moves."
   ],
   [
    "Refunds and fees",
    "Our payment processor keeps the 2% payment fee, so it isn’t refunded when a paid deal is cancelled, whoever cancels and whatever the reason. Delivery money a courier has already used isn’t refunded either. Everything else you paid comes back to you, and nothing is charged to anyone afterwards."
   ]
  ]
 ],
 "verify": [
  "Verification & limits",
  "Phone, ID, bank and CAC checks",
  "30 Oct 2026",
  2,
  [
   [
    "Your account limit",
    null,
    [
     "Phone only (accounts opened before ID was required): up to ₦50,000 in total until you verify.",
     "ID verified (NIN or BVN + selfie, done at sign-up for every new account): ₦1,000,000 account limit, plus the Verified badge.",
     "Registered business (CAC, BN or RC): ₦20,000,000 account limit, the Registered business badge and payouts to a business account."
    ]
   ],
   [
    "Identity",
    "Every account is tied to your NIN or BVN at sign-up. Your legal name comes from NIMC or NIBSS and can’t be edited in the app. If it changes, update NIMC first and we’ll refresh it."
   ],
   [
    "Payout bank",
    "Payouts only go to a bank account in your own name. Reordered names are fine; other mismatches are blocked. Changing your payout bank needs a selfie check, and a new bank has a 24-hour payout hold."
   ],
   [
    "Business verification",
    "A verified director or proprietor submits the CAC number and certificate. We check it live with the CAC registry."
   ],
   [
    "Living outside Nigeria",
    null,
    [
     "Sign up with a foreign number and email. Codes come by WhatsApp or email, never SMS.",
     "You still verify with your NIN or BVN and a selfie.",
     "Instead of a Nigerian SMS check, send ₦50 from a Nigerian bank account in your name. We refund it straight away.",
     "Your account limit is ₦1,000,000, or ₦20,000,000 with CAC. The first payout to a new bank is held for 24h.",
     "Face ID or fingerprint is required for log-in and releases."
    ]
   ]
  ]
 ],
 "prohibited": [
  "Prohibited items",
  "What can’t be traded on Cleer",
  "30 Oct 2026",
  1,
  [
   [
    "Not allowed",
    null,
    [
     "Weapons, ammunition and explosives",
     "Illegal drugs and unlicensed medicines",
     "Counterfeit, stolen or smuggled goods",
     "Crypto, gift cards, FX and other money-like items",
     "Gambling, adult content and anything illegal in Nigeria"
    ]
   ],
   [
    "What happens",
    "Agreements for prohibited items are cancelled and refunded to the payer. Repeated attempts can lead to account closure and a report to the authorities."
   ]
  ]
 ],
 "escrow": [
  "How escrow & release work",
  "When money moves and why",
  "2 Oct 2026",
  2,
  [
   [
    "While funds are held",
    "Your money sits in escrow. The other side can see it’s secured but can’t withdraw it."
   ],
   [
    "Releasing",
    "Tap “Release funds” once you’ve checked the item or work. The seller is paid to their verified bank in minutes."
   ],
   [
    "Inspection windows",
    null,
    [
     "In person: released the moment you give your handover code. Check the item first.",
     "Perishables (food, cakes, flowers, fresh produce): 2 hours.",
     "Everything else delivered by courier, rider or bus park: 24 hours."
    ]
   ],
   [
    "Reminders",
    "For 24h windows we remind you by push and SMS when 12h, 4h and 1h are left; for perishables, at 1h and 15m. After the window closes, release can’t be reversed."
   ],
   [
    "Automatic release (goods)",
    "You have 24h after delivery to inspect (2h for perishables). If you don’t report an issue in that time, funds release automatically. Sellers at Gold level and above get a 12h window. Cleer can pause a release when delivery proof is weak."
   ],
   [
    "Handover codes",
    "Only share your 4-digit handover code once the item is in your hands. Entering it confirms delivery and starts the 24h check."
   ]
  ]
 ],
 "dispute": [
  "Dispute policy",
  "48h to respond · decision within 72h",
  "14 Sep 2026",
  2,
  [
   [
    "Reporting a problem",
    "Tap “Report issue” on the agreement within 24h of delivery (2h for perishables). In-person handovers can’t be disputed after you give your code, except for hidden faults or fraud. Add photos and, if you have one, an unboxing video. Funds stay locked from that moment."
   ],
   [
    "Timeline",
    null,
    [
     "The other party has 48h to respond with their side.",
     "Cleer decides within 72h of the report.",
     "If one side doesn’t respond or sends no evidence, we usually rule for the other side."
    ]
   ],
   [
    "Possible outcomes",
    null,
    [
     "Full release to the seller",
     "Full refund to the buyer, usually after the item is returned",
     "Partial refund, for example when only part of an order arrived"
    ]
   ],
   [
    "Returns",
    "If a return is needed, the buyer uploads the return waybill and the seller confirms receipt with a photo before the refund."
   ]
  ]
 ],
 "refunds": [
  "Refunds & returns",
  "Where and how fast your money comes back",
  "5 Oct 2026",
  1,
  [
   [
    "Timelines",
    null,
    [
     "Bank transfer, USSD or OPay: within 24h of the decision.",
     "Card: 3–7 working days, depending on your bank."
    ]
   ],
   [
    "Where refunds go",
    "Refunds always go back to the method you paid with."
   ],
   [
    "Payment fee",
    "When a paid deal is cancelled you get back what you paid minus the 2% payment fee, and minus any delivery money a courier has already used. This is the same whoever cancels."
   ],
   [
    "Didn’t arrive",
    "If nothing is sent by the agreed delivery date (or 5 days after payment if no date was set), you can cancel 48 hours later and get your money back, less the 2% payment fee."
   ],
   [
    "Partial refunds",
    "When part of an order was delivered, the agreed amount goes to the seller and the rest comes back to you."
   ]
  ]
 ],
 "delivery": [
  "Delivery & evidence",
  "Courier, rider, bus park and in person",
  "30 Oct 2026",
  2,
  [
   [
    "Delivery methods",
    null,
    [
     "Courier: live tracking from GIG, Kwik and other partners.",
     "Rider: the rider gets an SMS link, no app needed.",
     "Bus park: the buyer collects from the park.",
     "In person: meet at a public place, check the item, then give your handover code. Funds release instantly, so there’s no inspection window afterwards."
    ]
   ],
   [
    "Trusted person on the ground",
    "If you’re abroad, name someone in Nigeria to receive and check a delivery. They get an SMS link, check the item, then give the rider your handover code. They can report a problem with photos, and can release the money only if you allow it. They only ever see that one delivery."
   ],
   [
    "Evidence that protects you",
    "A handover code, courier tracking, a park photo or an unboxing video settles disputes fastest. For bus park pickups, film yourself opening the parcel at the park; without it, a person reviews the case, which usually takes 72h."
   ]
  ]
 ],
 "links": [
  "Payment links & storefronts",
  "Selling through cleerpayments.com",
  "30 Oct 2026",
  1,
  [
   [
    "How they work",
    "Payment links and your cleerpayments.com storefront let buyers pay you from Instagram, WhatsApp, a website or ads. Every payment goes into escrow, the same as a normal agreement."
   ],
   [
    "Your responsibilities",
    null,
    [
     "Describe items honestly with your own photos.",
     "Keep prices and stock up to date.",
     "Only list items you’re allowed to sell."
    ]
   ],
   [
    "Link safety",
    "Real Cleer links start with cleerpayments.com. Buyers can paste any link into “Verify a link” to check it."
   ]
  ]
 ],
 "levels": [
  "Seller badge & Cleer Levels",
  "How levels and badges are earned and lost",
  "30 Oct 2026",
  2,
  [
   [
    "Levels",
    null,
    [
     "Bronze · 1+ completed transaction: buyer protection and standard support.",
     "Silver · 25+ completed, 0 lost disputes: standard 24h auto-release, 10% fee cashback, Silver badge.",
     "Gold · 50+ completed, ID verified: 12h auto-release, 25% fee cashback, priority support, featured storefront.",
     "Platinum · 200+ completed, business verified: lowest fees, a dedicated account manager, same-day dispute decisions."
    ]
   ],
   [
    "Badges",
    "Your Verified or Registered business badge, level and trust score show on your profile, payment links and storefront."
   ],
   [
    "Losing a badge",
    "Lost disputes, prohibited items or signs of fraud can lower your level or remove your badge. Your trust score is tied to your NIN or BVN, so it can’t be reset with a new account."
   ]
  ]
 ],
 "referral": [
  "Referral terms",
  "Earn ₦1,000 per friend",
  "20 Oct 2026",
  1,
  [
   [
    "How it works",
    null,
    [
     "Share your code or link.",
     "Your friend gets ₦500 off their first transaction fee.",
     "You get ₦1,000 when they complete a transaction of ₦10,000 or more."
    ]
   ],
   [
    "Rules",
    "Bonuses are paid automatically to your payout bank. Self-referrals and duplicate accounts are rejected."
   ]
  ]
 ],
 "privacy": [
  "Privacy policy",
  "NDPA-compliant · we never sell your data",
  "30 Oct 2026",
  2,
  [
   [
    "What we collect",
    "Your NIN or BVN, selfie, phone number, email, payout bank, transactions, chats and device details."
   ],
   [
    "Why",
    "To verify who you are, move money safely, settle disputes, prevent fraud and meet legal requirements."
   ],
   [
    "Who sees what",
    "Other users only see your first name, last initial, trust score and verification badge. Never your NIN, BVN, phone or bank details. We share data only with payment, verification and delivery partners where needed, or when the law requires it."
   ],
   [
    "Your rights",
    "Under the Nigeria Data Protection Act you can download your data, correct it or ask us to delete it, except records we must keep by law. Use Data & privacy in Profile."
   ],
   [
    "Analytics",
    "Anonymous usage analytics help us improve Cleer. You can turn them off in Data & privacy."
   ]
  ]
 ],
 "security": [
  "Account security",
  "How we keep your money safe",
  "11 Oct 2026",
  1,
  [
   [
    "What we do",
    null,
    [
     "A selfie check before payout bank changes.",
     "A 24-hour hold on payouts to a new bank.",
     "An alert when a new device signs in.",
     "If we suspect a takeover, we freeze the account, sign out all devices and ask for a selfie check."
    ]
   ],
   [
    "What you should do",
    "Never share your password, SMS codes or handover code with anyone, including people claiming to be Cleer. Cleer staff will never ask for them."
   ]
  ]
 ]
};
