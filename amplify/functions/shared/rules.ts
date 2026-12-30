// v6 · single source of truth for product rules (backend).
// Mirror: packages/cleer_core/lib/config/cleer_rules.dart and web/src/rules.js.

const H = 3_600_000;

export const RULES = {
  // CBN three-tier KYC for individuals (Customer Due Diligence Regulations 2023, reg. 16; circular of 1 Dec 2023), owner
  // 18 Dec 2026. Each figure is the most a person may pay or be paid in one Lagos day (item price only: delivery money
  // passes through). NIN = one of NIN or BVN (Tier 1). BOTH = NIN and BVN (Tier 2). BUSINESS is Cleer's own ceiling
  // for a CAC-registered business: the tiers are for individuals. PHONE is the allowance on testing deploys only:
  // where ID is required from day one (production) an account with neither number can transact nothing (limits.ts).
  // Not built: Tier 3 (address proof, no set limit) and the Tier 1 / Tier 2 balance caps (₦300,000 / ₦500,000):
  // Cleer holds no wallet balance for a person (walletEnabled is false).
  limits: { PHONE: 50_000, NIN: 50_000, BOTH: 200_000, BUSINESS: 20_000_000 },
  // Back-3-Reminders: suggestions (dates, usual visits) never arrive in quiet hours (Lagos time) and at most this many
  // a day. Deal updates and security alerts are not suggestions and always come through. A seller's listing with
  // lowStockAt or fewer left shows as running low.
  // Back-1-Home "Buy again": of someone's newest finished deals, at most buyAgainCandidates are checked and
  // buyAgainShown shop orders are offered.
  comeBack: { quietFromHour: 21, quietToHour: 7, suggestionsPerDay: 1, lowStockAt: 3, buyAgainCandidates: 12, buyAgainShown: 3, payAgainShown: 3 },
  // internationalCardRate: what Flutterwave charges on a card issued outside Nigeria (confirm on the live account).
  // The buyer pays all of it above the normal fee when they choose to pay with a foreign card.
  // Level cashback is a Cleer-paid perk the owner keeps to attract customers (5 Dec 2026); reward-limits.ts fences it.
  // The Cleer fee (owner, 19 Dec 2026): gatewayRate of the deal plus `flat` naira, never less than `min` and never
  // more than `cap`. One fee: it covers the payment provider's charge, VAT on it and messages (gatewayFeeFor below).
  // The ₦5,000 cap only pays for itself on a provider whose own fee is capped (about ₦2,000).
  fees: { gatewayRate: 0.025, flat: 150, min: 250, cap: 5_000, internationalCardRate: 0.048, cleerServiceRate: 0, cashback: { SILVER: 0.10, GOLD: 0.25 } },
  // codeMs / codePerishableMs: the buyer gave the handover code, so they are holding the item. Their check is short and
  // the seller is paid when it ends (CEO, 19 Dec 2026). The longer windows are for a delivery nobody confirmed with a code.
  inspection: { standardMs: 24 * H, perishableMs: 2 * H, goldMs: 12 * H, milestoneSilenceMs: 72 * H, codeMs: 1 * H, codePerishableMs: 30 * 60_000 },
  disputes: { responseMs: 48 * H, decisionMs: 72 * H },
  // A seller's first payout bank account waits an hour before its first payout. A bank added or changed on an account
  // that already had one waits a day, and so does any new bank when the owner replaced a forgotten password or
  // recovered their number in the last day (the marks of a stolen sign-in). Owner's choice, 13 Dec 2026.
  payouts: { newBankHoldMs: 1 * H, changedBankHoldMs: 24 * H, nameMatchMin: 0.85,
    // What the bank charges to send money out, by the amount sent (Flutterwave's published NGN transfer fees).
    // Taken from the money being sent: the seller's payout, or unused delivery money going back to a buyer.
    sendCost: { tiers: [{ upTo: 5_000, cost: 10 }, { upTo: 50_000, cost: 25 }], above: 50 } },
  mutualCancelReviewAbove: 50_000,
  // The smallest deal one person can start with another, and the smallest price a seller can propose. Shop
  // listings (storefront.listingMinPrice) and payment links have their own, lower, floor.
  minDealAmount: 1_500,
  // Notices the team posts for every customer when banks, payouts, SMS codes or couriers are slow (service-notice.ts).
  // Each one ends by itself: defaultHours unless staff choose, never more than maxHours. shownAtOnce in the app.
  serviceNotices: { defaultHours: 6, maxHours: 72, titleMax: 60, bodyMax: 240, shownAtOnce: 2 },
  // v7 · cancellation & refunds
  cancellation: {
    acceptMs: 72 * H,            // seller must accept a buyer-created agreement within 72h
    payAfterAcceptMs: 48 * H,    // buyer must pay within 48h of the seller accepting
    requestReplyMs: 24 * H,      // other side answers a cancel request within 24h, else → dispute
    defaultDeliveryDays: 5,      // when no delivery date was agreed
    deliveryGraceMs: 48 * H,     // after the delivery date, before the buyer can cancel alone
    reviewAbove: 50_000,         // agreed cancellations above this go to the admin review queue
    openLinkAcceptMs: 24 * H,    // a seller confirms the amount a buyer typed on an open payment link
    bankDealAcceptMs: 48 * H,    // pay to a bank account: the named person accepts within this
    priceProposalAnswerMs: 72 * H, // the buyer answers a price the seller proposed
  },
  // After the buyer's own release, the payout waits this long so a mistake can still be reported.
  // coolOffMs: every release, the buyer's own or automatic, waits this long before the payout is sent; a problem can be
  // reported until reportCutoffMs before it ends, so a report can never race the payout.
  // coolOffCodeMs: no wait at all when the handover code was used. The buyer checked the item in person, gave the code,
  // and then either released it themselves or let their check time run out.
  release: { coolOffMs: 2 * H, coolOffCodeMs: 0, extraCheckMs: 24 * H, reportCutoffMs: 10 * 60_000 },
  // A forgotten password can be replaced with only a texted code, so that code is what a scammer asks a buyer for.
  // Money the buyer releases in this time after a reset is sent when the time is up, not after the usual cool-off.
  // Nothing else waits: payouts to a seller's own bank carry on (shared/password-reset-guard.ts).
  // newDeviceWindowMs: how long a device is "new" to an account (takeover-lock.ts). While an account is locked its
  // payouts are held for takeoverPayoutHoldMs, or until it is unlocked. A locked-out person gets
  // takeoverFaceTriesPerDay tries a day at proving who they are with their ID and a selfie.
  // numberInUseWindowMs: a phone number never leaves an account that was opened, signed in to or changed within this
  // time (number-guard.ts). Longer than a sign-in lasts without a password (30 days), so an account kept open on a
  // phone is never mistaken for a dead one.
  security: { passwordResetReleaseWaitMs: 24 * H, newDeviceWindowMs: 24 * H, takeoverPayoutHoldMs: 30 * 24 * H, takeoverFaceTriesPerDay: 3, numberInUseWindowMs: 90 * 24 * H,
    // A passed ID-and-selfie check from a phone the server can't identify allows one payout bank change this long.
    bankIdCheckPassMs: 15 * 60_000 },
  // When a payment goes wrong (shared/payment-issue.ts). An underpaid transfer is held this long for the rest; a bank
  // debit that hasn't reached Cleer is watched this long before the bank is expected to reverse it; a buyer whose
  // card payment was reversed has this long to pay again. USSD sessions close after about this many seconds.
  paymentIssues: { underpaidTopUpMs: 48 * H, debitWatchMs: 24 * H, reversalRepayMs: 24 * H, overpaidRefundWorkingDays: 1, ussdSessionSeconds: 30 },
  // Saved cards (owner, 28 Dec 2026; shared/saved-cards.ts). A buyer may keep a card after a verified card payment and
  // pay with it next time. Above maxChargeNaira the buyer pays with a new card on Flutterwave's page (the full card
  // check). Never offered, and refused by the server, while the account is under a security hold (locked, a recent
  // password reset, or a phone new to the account).
  savedCards: { on: true, maxChargeNaira: 500_000 },
  delivery: { quoteHoldMs: 30 * 60_000, riderLinkDays: 7, riderNearMinutes: 5, riderCitySpeedKmh: 20,
    // Edge-Del-Lost: a courier parcel with no scan for courierQuietMs is chased; the courier then has courierFindMs to
    // find it before Cleer declares it lost (buyer refunded from the held money, claim on the courier's cover for the seller).
    courierQuietMs: 48 * H, courierFindMs: 72 * H },
  // A parcel shipped abroad takes longer to arrive and clear customs than one inside Nigeria.
  international: {
    defaultDeliveryDays: 21,
    deliveryGraceMs: 7 * 24 * H,
    inspectionMs: 72 * H,
    payAfterAcceptMs: 72 * H,
    maxDeliveryDays: 90,
  },
  // What a courier usually costs, shown while the buyer types their address. Recent real prices for the route once
  // there are enough of them; until then these typical ranges.
  deliveryEstimate: { minSamples: 5, keep: 30, sameState: [1_500, 3_000] as const, otherState: [3_500, 8_000] as const,
    // When delivery would cost more than this share of the item, the buyer is offered meeting up or picking up instead.
    heavyShare: 0.5 },
  // Made-to-order deposits and jobs in stages (shared/order-terms.ts). Mirror: CleerRules deposit*/event*/tailor*.
  orders: {
    listingMinPrice: 100,
    // A shop is open to any seller with a verified ID and a payout bank (shared/shop-rules.ts). Until they have
    // completed this many deals, one order's items may cost at most this much. Mirror: CleerRules.newSeller*.
    newSellerDeals: 3, newSellerOrderCapNgn: 50_000,
    // A shop's own delivery on a listing (Nearby: "Delivery · rider, today ₦2,500"): at most this much, the same cap
    // delivery-action puts on a seller's own rider when no courier price is known. Delivered within this many days.
    listingOwnDeliveryFeeMax: 5_000, listingOwnDeliveryDaysMax: 7,
    // A service's call-out fee (Nearby-Service: "Call-out ₦0"), paid with the job and held with it.
    listingCallOutFeeMax: 50_000,
    depositPercentMin: 10, depositPercentMax: 90,
    depositDefaultPercent: { cake: 50, photoVideo: 50, rentals: 50, other: 50, makeup: 30, entertainment: 30, hair: 20 } as Record<string, number>,
    depositStartDaysMax: 3, depositStartDaysMaxExcellent: 7, depositEarlyStartTrustMin: 85, depositReminderDaysBefore: 1,
    collectionLateAfterMs: 2 * H, collectionHoldUntilHour: 18,
    // Dep-7 (shared/deposit-no-show.ts): a customer who hasn't collected is messaged up to noShowNudges times,
    // noShowNudgeEveryMs apart, from collectionLateAfterMs past the collection time.
    noShowNudges: 3, noShowNudgeEveryMs: H,
    eventPartPercents: [20, 50, 30], eventDepositHoldDays: 7, eventShoppingDueDaysBefore: 4, eventShoppingReleaseDaysBefore: 3,
    eventBalanceDueDaysBefore: 2, eventEarlyCancelKeepPercent: 10,
    tailorStagePercents: [40, 32, 28], jobReminderDaysBefore: 3,
    // A service booking with no problem reported is the seller's this long after the booking time (not wired yet).
    serviceAutoReleaseAfterBookingMs: 2 * H,
    // A booked customer who doesn't come (shared/booking-no-show.ts). Mirror: CleerRules.bookingNoShow*.
    bookingNoShowPercent: 30, bookingNoShowWaitMs: 30 * 60_000,
    // Biz-Bookings: each seller can turn the no-show claim off for new bookings (Storefront.bookingNoShowOff).
    // Svc-6: the customer's 4-digit service code. Shown only to them; the seller types it when the work is done.
    // Five wrong tries lock it for serviceCodeLockMs. A code lasts serviceCodeValidMs, then a new one is made.
    serviceCodeAttempts: 5, serviceCodeLockMs: 30 * 60_000, serviceCodeValidMs: 72 * H,
  },
  // Pay codes (Pay via Cleer button, QR and typed code). The limits and thresholds are examples for the risk team to set.
  // Mirror: CleerRules.payCode* (packages/cleer_core/lib/config/cleer_rules.dart). Logic: shared/pay-code-guard.ts.
  payCodes: {
    photoAbove: 250_000,          // a live photo of the item is needed above this price
    reportsToPause: 3,            // this many buyer reports pause a code until a person has looked
    proofCodeMs: 30 * 60_000,     // the code written beside the item in the live photo is good for this long
    reviewTargetMs: 1 * H,        // staff aim to look at a code within this, during review hours
    reviewHours: [8, 20] as const, // Lagos time
    // By trust score. maxPerBuyer: null = the account limit; 0 = no pay codes.
    bands: [
      { band: 'AT_RISK', minTrust: 0, maxTrust: 39, maxPerBuyer: 0, photoAlways: false, reviewAlways: true },
      // A new seller is already ID-verified with a bank in their own name and capped per buyer, so their code opens
      // without a photo or a staff look (owner, 14 Dec 2026). Often-copied items still get a person's check.
      { band: 'NEW', minTrust: 0, maxTrust: 100, maxPerBuyer: 50_000, photoAlways: false, reviewAlways: false },
      { band: 'BUILDING', minTrust: 40, maxTrust: 59, maxPerBuyer: 150_000, photoAlways: false, reviewAlways: true },
      { band: 'GOOD', minTrust: 60, maxTrust: 79, maxPerBuyer: 500_000, photoAlways: false, reviewAlways: false },
      { band: 'EXCELLENT', minTrust: 80, maxTrust: 100, maxPerBuyer: null, photoAlways: false, reviewAlways: false },
    ],
    // Items scammers copy most get a person's check whatever the seller's score.
    secondCheckWords: ['iphone', 'samsung', 'phone', 'laptop', 'macbook', 'playstation', 'ps5', 'xbox', 'car', 'toyota', 'lexus', 'honda', 'generator', 'inverter', 'television', 'tv', 'camera', 'ipad', 'tablet'],
  },
  // Seller rewards for bringing buyers (Bring-1..4). Example figures; the fee-free reward is not granted yet.
  bringBuyers: { firstSaleFreeSales: 1, milestoneBuyers: 10, milestoneFreeSales: 10, newBuyerWindowDays: 30, tellPerDay: 30, tellAgainDays: 30, resultsDays: 30 },
  referral: { reward: 1_000, minTransaction: 10_000, friendDiscount: 500 },
  guarantee: { capPerDeal: 2_000_000 },
  diaspora: { bankCheckAmount: 50 },
  // priorityLevels (a level perk): people at these levels are answered first in the staff support queue. Everyone
  // else keeps the same reply targets as before; nobody waits longer than the complaint timelines allow.
  // A shop's name: its length, and how often it may change (owner, 14 Dec 2026). Mirror: CleerRules.shopName*.
  storefront: { nameMin: 3, nameMax: 40, nameChangeDays: 30 },
  // Ava asks at most this many follow-up questions while helping with one listing description (owner, 14 Dec 2026).
  ava: { listingQuestions: 5 },
  // Import products from pictures: how many at one go, and how many pictures a seller may have read in a day.
  import: { maxPictures: 10, maxDraftsPerDay: 30 },
  support: { maxMessagesPerDay: 50, priorityLevels: ['GOLD', 'PLATINUM'] as readonly string[] },
  // Complaint board, set by Nigerian practice (CBN: a tracking number at once, resolved within two weeks; fintechs reply
  // within a working day): the number by text and email straight away, a person replies within 1 working day, and it is
  // resolved within 14 days. Past that, or if they disagree, we tell them how to take it to the FCCPC.
  complaints: { replyWorkingDays: 1, resolveDays: 14 },
  // Edge-Del-Return (shared/returns.ts): a seller who owes the return courier has this long to pay for it.
  // priceMarginPercent: added to what the seller pays, for a dearer price at booking; what isn't used goes back to them.
  returns: { sellerPayMs: 48 * H, priceMarginPercent: 10 },
  // The seller's own rider couldn't deliver because the buyer didn't answer the rider or Cleer's call, and brought the
  // parcel back (shared/rider-trip-back.ts; CEO, 21 Dec 2026). riderTripBack: the deal then settles at once: the seller
  // gets the trip back (the deal's delivery fee, or the rider fee they paid) from the held money and the buyer the rest.
  // A buyer who refused it in person, a wrong address or a problem with the item stays with staff.
  // Failed deliveries with the seller's own rider (CEO, 21 Dec 2026, for impatient sellers and riders: short fixed
  // waits that end in something happening, never in waiting for staff). doorWaitMs: the rider waits at the buyer's door
  // this long before "Buyer not picking up" opens. maxAttempts: delivery attempts in all; after the last failure the
  // parcel goes back. returnCodeWaitMs: a seller who isn't there or won't give the return code for this long after the
  // rider arrives; the rider's location at the seller's address then confirms the return. returnNearM: how close that is.
  // returnStuckMs / returnLostMs: a return not confirmed by then alerts the rider, seller and staff, then is treated as lost.
  // freeRedeliveryKm / redeliveryExtraShare: going again from further away costs the buyer this share of the delivery fee.
  deliveryReturns: { riderTripBack: true, doorWaitMs: 10 * 60_000, maxAttempts: 2, returnCodeWaitMs: 30 * 60_000, returnNearM: 300,
    returnStuckMs: 2 * H, returnLostMs: 6 * H, freeRedeliveryKm: 3, redeliveryExtraShare: 0.5, extraPayWaitMs: 15 * 60_000 },
  // Trust bands, as packages/cleer_core/lib/config/trust_bands.dart. A drop of alertDrop points or into a lower band is alerted.
  trust: { bands: { excellent: 80, good: 60, building: 40 }, alertDrop: 5 },
  // Cleer on WhatsApp (shared/wa-bot/assistant.ts, design boards WA-Chat-*). brand: the header on every button message;
  // footer: under every button message. cards: the branded pictures under WHATSAPP_MEDIA_BASE; a card is the picture at
  // the top of its message, with the words as its caption, so it can never arrive after them. The deal steps' cards
  // (created, shared, pay, paid, release, released) carry the deal's amount and come from shared/wa-card.ts. Limits per number:
  // botMessages per botWindowSec, connectLinksPerHour, payCodesPerHour. A greeting while waiting for staff is always
  // answered ("a team member will reply", with the menu button), within botMessages. staffWaitMs: a hand-off nobody picked up, or a team member who
  // stopped replying, stops keeping the chat quiet after this long. Provider calls wait textTimeoutMs, or mediaTimeoutMs
  // for a picture (the provider fetches it first).
  whatsapp: { brand: 'Cleer', footer: 'Cleer · Payment held safely until delivery',
    cards: { welcome: 'wa-welcome.png' },
    botMessages: 30, botWindowSec: 600, connectLinksPerHour: 3, payCodesPerHour: 20, staffWaitMs: 2 * H,
    // linkIdleMs: a connected number that hasn't messaged Cleer for this long must connect again (wa-bot/store.ts). A
    // Nigerian number is only given to someone new after months switched off, so a number active within this window
    // can't have been recycled. Every message from the number restarts it; notifications sent to it don't.
    linkIdleMs: 90 * 24 * H,
    textTimeoutMs: 8_000, mediaTimeoutMs: 20_000,
    // Find a product by typing in chat (shared/wa-bot/find-flow.ts): items shown in one reply, searches a number may run an hour.
    find: { shown: 3, perHour: 20 } },
  // Cleer asks a shop on WhatsApp for a buyer (shared/shop-ask.ts; owner, 14 Dec 2026). The shop never asked to hear
  // from Cleer, so: perBuyerDay questions a buyer may have sent, perShopDay questions one shop gets from everyone,
  // allDay in total. sameShopHours: the same buyer cannot have the same shop asked again sooner. askHours: how long a
  // reply is waited for. maxWaiting: unanswered questions kept per shop. phoneDays: how long a number from a Google
  // search may be used. replyMax: how much of a reply the buyer is shown.
  shopAsk: { perBuyerDay: 10, perShopDay: 3, allDay: 300, sameShopHours: 24, askHours: 48, maxWaiting: 5, phoneDays: 7, replyMax: 200 },
  // Shop team (Biz-Staff, Staff-Invite; shared/store-staff.ts). maxStaff: people on a shop's team besides the owner.
  // ordersDays: how far back staff see the shop's orders. chatPerHour: buyer-chat messages one team member may send
  // in an hour. Staff never see payouts or bank details, and never release or refund money (owner decision, 9 Dec 2026).
  shopTeam: { maxStaff: 5, ordersDays: 60, chatPerHour: 60, chatMaxChars: 1000 },
  walletEnabled: false,
  // Pay without an account (shared/guest-session.ts, guest-risk.ts), owner 9 Dec 2026: Nigeria is treated as high risk,
  // so every check fails closed. Codes only to these countries' numbers; no code for a number whose SIM changed within
  // simSwapHours, or that is reported (reportsBlockAt or more) or restricted. Without ID a guest may pay up to
  // perDeal a deal and perDay / perMonth in all, and at most dealsPerDay deals; above that they make an account and
  // verify their ID.
  // CBN's tiered KYC: a guest is held to Tier 1, so their BVN is checked (and must be registered to the same number)
  // and the limits sit inside the lowest published Tier 1 figure (₦30,000 a day). idTriesPerDay: BVN lookups a
  // number may make in a day, so nobody can try BVNs one after another.
  guestPay: { countries: ['+234'], simSwapHours: 168, reportsBlockAt: 1, perDeal: 30_000, perDay: 30_000, perMonth: 100_000, dealsPerDay: 3, idTriesPerDay: 3 },
  // Two pricing proposals, built but switched OFF (9 Dec 2026): the owner turns one on here and in cleer_rules.dart.
  // Fee-2-Checkout: a buyer's first `deals` deals carry no Cleer fee (Cleer absorbs the payment fee), at most
  //   `maxFeePerDeal` naira of fee each, so one large deal can't take the offer far. Shared/proposals.ts.
  // Back-5-Level: levels by deals finished (no dispute lost; buying and selling both count) and Trust Score, with
  //   their perks. `feeBackPerMonth`: deals a Silver gets the fee back on each month. Deals under `minDeal` and more
  //   than `samePersonPerYear` deals a year with the same person don't count.
  proposals: {
    // Owner, 19 Dec 2026: ON, one deal. A buyer's first deal, up to ₦100,000, carries no Cleer fee, to attract customers.
    firstDealsFree: { on: true, deals: 1, maxFeePerDeal: 2_650 }, // 2,650 is the fee on a ₦100,000 deal
    levelPerks: {
      on: false, minDeal: 2_000, samePersonPerYear: 3,
      levels: [
        { level: 'SILVER', deals: 10, trust: 0, feeBackPerMonth: 1, lowerFeeRate: null, sameDayPayout: false },
        { level: 'GOLD', deals: 40, trust: 80, feeBackPerMonth: 1, lowerFeeRate: 0.015, sameDayPayout: false },
        { level: 'PLATINUM', deals: 150, trust: 90, feeBackPerMonth: 1, lowerFeeRate: 0.015, sameDayPayout: true },
      ],
    },
  },
} as const;

export type LevelName = 'BRONZE' | 'SILVER' | 'GOLD' | 'PLATINUM' | string | null | undefined;
const goldOrAbove = (lvl: LevelName) => lvl === 'GOLD' || lvl === 'PLATINUM';

/** 0 = release now (meetup). Perishables are capped at 2h, even for Gold sellers. */
export function inspectionWindowMs(p: { deliveryMethod?: string | null; isPerishable?: boolean | null; sellerLevel?: LevelName; abroad?: boolean | null; codeUsed?: boolean | null }): number {
  if (p.deliveryMethod === 'MEETUP') return 0;
  // The buyer gave the handover code at the door: 1 hour to check, 30 minutes for food. Not for goods sent abroad.
  if (p.codeUsed && !p.abroad) return p.isPerishable ? RULES.inspection.codePerishableMs : RULES.inspection.codeMs;
  // Abroad, the buyer (or the person receiving it) may need longer to collect from customs or a depot and check it.
  if (p.abroad && !p.isPerishable) return RULES.international.inspectionMs;
  const base = goldOrAbove(p.sellerLevel) ? RULES.inspection.goldMs : RULES.inspection.standardMs;
  return p.isPerishable ? Math.min(base, RULES.inspection.perishableMs) : base;
}

/** Reminder points as time LEFT. Keys are stored in Agreement.remindersSent so each fires once. */
export function reminderPoints(windowMs: number): { key: string; leftMs: number; label: string }[] {
  if (windowMs <= RULES.inspection.codePerishableMs) return [
    { key: '15m', leftMs: 15 * 60_000, label: '15 minutes' },
    { key: '5m', leftMs: 5 * 60_000, label: '5 minutes' },
  ].filter(r => r.leftMs < windowMs);
  if (windowMs <= RULES.inspection.codeMs) return [
    { key: '30m', leftMs: 30 * 60_000, label: '30 minutes' },
    { key: '10m', leftMs: 10 * 60_000, label: '10 minutes' },
  ];
  if (windowMs <= RULES.inspection.perishableMs) return [
    { key: '1h', leftMs: 1 * H, label: '1 hour' },
    { key: '15m', leftMs: 15 * 60_000, label: '15 minutes' },
  ];
  return [
    { key: '12h', leftMs: 12 * H, label: '12 hours' },
    { key: '4h', leftMs: 4 * H, label: '4 hours' },
    { key: '1h', leftMs: 1 * H, label: '1 hour' },
  ].filter(r => r.leftMs < windowMs);
}

/** How long a release waits before the payout is sent: nothing when the handover code was used, the usual cool-off otherwise. */
export const releaseWaitMs = (codeUsed: boolean) => codeUsed ? RULES.release.coolOffCodeMs : RULES.release.coolOffMs;

export const humanWindow = (ms: number) => ms >= H ? `${Math.round(ms / H)}h` : `${Math.round(ms / 60_000)} minutes`;

// ---------------- v7 · cancellation fee policy ----------------
/** Why an agreement was cancelled. Stored on Agreement.cancelReason (server-written only). */
export type CancelReason =
  | 'RETAINER_EXPIRED'    // this month's verified payment arrived after the month ended
  | 'BOOKING_EXPIRED'     // payment confirmed after its appointment had started
  | 'STOCK_UNAVAILABLE'   // a paid order lost the race for available stock
  | 'UNPAID'               // cancelled before any money moved
  | 'PAY_EXPIRED'          // seller accepted, buyer didn't pay within 48h
  | 'NOT_ACCEPTED'         // seller never accepted (legacy: buyer had already paid)
  | 'BUYER_BEFORE_ACCEPT'  // legacy: buyer paid, then cancelled before the seller accepted
  | 'SELLER_DECLINED'      // legacy: buyer paid, seller declined
  | 'MUTUAL'               // buyer asked, seller agreed after payment (buyer's choice → fee kept)
  | 'SELLER_CANCEL'        // seller asked, buyer agreed after payment (buyer not at fault → full refund, fee recovered from seller)
  | 'SELLER_NO_DELIVERY'   // seller missed the delivery date + 48h; buyer cancelled
  | 'DISPUTE_BUYER'        // dispute decided for the buyer
  | 'PROHIBITED'           // banned item listed by the seller
  | 'PARCEL_LOST'          // the courier lost the parcel (Edge-Del-Lost); the seller is paid from the courier's cover
  | 'CUSTOMER_NO_SHOW'     // a deposit order the customer never collected (Dep-7): the seller keeps the deposit, the rest goes back
  | 'BUYER_REFUSED'        // the buyer refused the parcel at the door by their own choice (shared/door-outcome.ts): delivery spent is kept
  | 'TRIP_NOT_MADE'        // the rider's second trip didn't happen: the buyer's extra goes back in full (rider-extra.ts)
  | 'ADMIN';               // manual admin refund (admin chooses fee handling)

/**
 * No debts (owner, 8 Dec 2026): nothing is ever carried to a later payout. When a paid deal is cancelled, the payment
 * fee already spent on the payment, and any courier money already spent, stay out of the refund at that moment,
 * whoever asked for the cancel and whatever the reason. The buyer gets the rest. The seller owes nothing afterwards.
 * Cleer never carries either cost. (`feeToBuyer` and `recoverFromSeller` are kept, always false, because the app,
 * the admin console and stored refund rows read them.)
 */
export const FEE_POLICY: Record<CancelReason, { feeToBuyer: boolean; recoverFromSeller: boolean; label: string }> = {
  RETAINER_EXPIRED:    { feeToBuyer: false, recoverFromSeller: false, label: 'Retainer month ended' },
  BOOKING_EXPIRED:     { feeToBuyer: false, recoverFromSeller: false, label: 'Appointment already started' },
  STOCK_UNAVAILABLE:   { feeToBuyer: false, recoverFromSeller: false, label: 'Item sold out' },
  UNPAID:              { feeToBuyer: false, recoverFromSeller: false, label: 'Cancelled before payment' },
  PAY_EXPIRED:         { feeToBuyer: false, recoverFromSeller: false, label: 'Not paid in time' },
  NOT_ACCEPTED:        { feeToBuyer: false, recoverFromSeller: false, label: 'Seller didn’t accept in time' },
  BUYER_BEFORE_ACCEPT: { feeToBuyer: false, recoverFromSeller: false, label: 'You cancelled before the seller accepted' },
  SELLER_DECLINED:     { feeToBuyer: false, recoverFromSeller: false, label: 'Seller declined' },
  MUTUAL:              { feeToBuyer: false, recoverFromSeller: false, label: 'Cancelled by agreement' },
  // CEO, 20 Dec 2026: the seller's choice, so the buyer gets the fee back too. Cleer absorbs it; nothing is taken from the seller.
  SELLER_CANCEL:       { feeToBuyer: true,  recoverFromSeller: false, label: 'Seller cancelled' },
  SELLER_NO_DELIVERY:  { feeToBuyer: false, recoverFromSeller: false, label: 'Seller didn’t deliver' },
  DISPUTE_BUYER:       { feeToBuyer: false, recoverFromSeller: false, label: 'Dispute decided for the buyer' },
  PROHIBITED:          { feeToBuyer: false, recoverFromSeller: false, label: 'Prohibited item' },
  PARCEL_LOST:         { feeToBuyer: false, recoverFromSeller: false, label: 'Parcel lost by the courier' },
  CUSTOMER_NO_SHOW:    { feeToBuyer: false, recoverFromSeller: false, label: 'Not collected' },
  BUYER_REFUSED:       { feeToBuyer: false, recoverFromSeller: false, label: 'Refused at the door' },
  TRIP_NOT_MADE:       { feeToBuyer: true,  recoverFromSeller: false, label: 'Second trip not made' },
  ADMIN:               { feeToBuyer: false, recoverFromSeller: false, label: 'Refund by Cleer' },
};

type DeliveryMoney = { amount?: number | null; deliveryFee?: number | null; deliveryFeeState?: string | null; deliveryBookedPrice?: number | null };
const kobo2 = (n: number) => Math.round(n * 100) / 100;

/** The courier fee the buyer paid with the item. `Agreement.amount` is the whole escrow and already includes it. */
export function deliveryFeeOf(a: DeliveryMoney): number {
  const fee = Number(a.deliveryFee ?? 0), total = Number(a.amount ?? 0);
  // A courier payment (the buyer's extra, or the seller's own) may be all delivery money; on any other deal a fee as
  // large as the whole amount would leave no item price, so it is treated as a mistake and ignored.
  const allDelivery = (a as any).serviceKind === 'DELIVERY_TOPUP' || (a as any).serviceKind === 'DELIVERY_SELLER';
  return Number.isFinite(fee) && fee > 0 && (fee < total || (allDelivery && fee === total)) ? kobo2(fee) : 0;
}

/** The price of the goods or service alone: what the seller is paid from, and what a dispute split divides. */
export const itemAmountOf = (a: DeliveryMoney): number => kobo2(Number(a.amount ?? 0) - deliveryFeeOf(a));

/** Delivery money already committed to a courier. It is no longer in escrow to hand back, so whoever is at fault pays it. */
export function deliverySpentOf(a: DeliveryMoney): number {
  if (a.deliveryFeeState !== 'BOOKED' && a.deliveryFeeState !== 'SPENT') return 0;
  const fee = deliveryFeeOf(a), booked = Number(a.deliveryBookedPrice);
  // If the courier cost less than the buyer paid, only that much is spent; the rest goes back to the buyer.
  return Number.isFinite(booked) && booked > 0 && booked < fee ? kobo2(booked) : fee;
}

/**
 * Refund maths, shared by process-refund, the app preview and the admin console. One rule for every reason:
 * refund = paid − payment fee − courier money already spent − courier charges put on the buyer, never below zero.
 * The one exception is a reason whose FEE_POLICY says the fee goes back to the buyer (a seller's own cancellation):
 * there the fee is not kept back, Cleer absorbs it, and nothing is recovered from the seller.
 * `deliverySpent` is courier money already used: it is no longer held, so it cannot be handed back.
 * `feeWaived` is only still set on a deal paid under a retired fee-free promo: no fee was collected from anyone, so
 * none is kept back, and the buyer gets what they paid.
 * `adminFeeToBuyer` / `adminRecover` are accepted and ignored: staff can no longer move the fee onto the seller.
 */
export function refundBreakdown(p: { paid: number; gatewayFee: number; reason: CancelReason; feeWaived?: boolean | null; adminFeeToBuyer?: boolean | null; adminRecover?: boolean | null; deliverySpent?: number | null; buyerCharges?: number | null; creditedBack?: number | null; deliveryCoveredByCleer?: boolean | null }) {
  const pol = FEE_POLICY[p.reason];
  const collected = p.feeWaived ? 0 : Math.max(0, Math.round(p.gatewayFee * 100) / 100);
  const feeToBuyer = pol.feeToBuyer && collected > 0;
  const fee = feeToBuyer ? 0 : collected;
  const spent = Math.max(0, kobo2(Number(p.deliverySpent ?? 0)));
  // A parcel refused for the seller's fault (shared/door-outcome.ts cleerCoversDelivery): the buyer gets the delivery
  // back as well and Cleer pays what the rider was already paid.
  const deliveryCovered = p.deliveryCoveredByCleer ? spent : 0;
  const deliveryKept = spent - deliveryCovered;
  // Courier charges staff already put on the buyer (a second attempt, a return) come out of what goes back to them.
  // `creditedBack` is money already handed back outside a refund: on a deal paid under a retired fee-free promo, what
  // the buyer paid above the deal amount went to their rewards balance. It is not paid back a second time.
  const creditedBack = Math.max(0, kobo2(Number(p.creditedBack ?? 0)));
  const beforeCharges = Math.max(0, kobo2(p.paid - fee - deliveryKept - creditedBack));
  const chargesKept = Math.min(beforeCharges, Math.max(0, kobo2(Number(p.buyerCharges ?? 0))));
  const refund = kobo2(beforeCharges - chargesKept);
  return { refund, feeKept: fee, feeToBuyer, deliveryKept, deliveryCovered, chargesKept, recoverFromSeller: 0, label: pol.label };
}

/** The Cleer fee on a deal of `amount` (item plus delivery), to the kobo: a rate plus a flat part, with a floor and a cap. */
export const gatewayFeeFor = (amount: number) => {
  if (!(amount > 0)) return 0;
  const f = RULES.fees;
  return Math.min(f.cap, Math.max(f.min, Math.round((amount * f.gatewayRate + f.flat) * 100) / 100));
};

/**
 * The fee a refund is worked out with: the fee recorded when the deal was paid, so a deal paid under an older fee is
 * never held to today's. Only a payment with no fee on record falls back to today's fee. Used by the preview and by
 * the refund itself, so they cannot disagree.
 */
export const refundGatewayFee = (storedFee: number | null | undefined, amount: number) => {
  const stored = Number(storedFee ?? 0) || 0;
  return stored > 0 ? Math.round(stored * 100) / 100 : gatewayFeeFor(amount);
};

/** Paid boost in Find a product. Paid from the rewards balance; at most this many sponsored results per search. */
export const BOOST = { price: 2000, days: 7, maxPerSearch: 2 } as const;

/** A flat send cost set for the payment account (an env value). Null when it is not set, so the tiers apply. */
function flatSendCost(raw: string | undefined): number | null {
  if (raw == null || raw.trim() === '') return null;
  const n = Number(raw);
  return Number.isFinite(n) && n >= 0 && n <= 1000 ? kobo2(n) : null;
}

/** The bank charge by tier for money about to be sent. `flat` (when given) replaces the tiers. */
export function sendCostFor(amountNgn: number, flat: number | null = null): number {
  if (!Number.isFinite(amountNgn) || amountNgn <= 0) return 0;
  if (flat != null) return flat;
  // The bank charges by what is actually sent, which is the amount less the charge itself. So ₦5,005 is sent as
  // ₦4,995 and costs ₦10, not ₦25: nobody is charged a tier the transfer never reached.
  for (const t of RULES.payouts.sendCost.tiers) if (kobo2(amountNgn - t.cost) <= t.upTo) return t.cost;
  return RULES.payouts.sendCost.above;
}

/** The charge that was taken when `sentNgn` is what actually left: the inverse of `sendCostFor`. */
export function sendCostOfSent(sentNgn: number, flat: number | null = null): number {
  if (!Number.isFinite(sentNgn) || sentNgn <= 0) return 0;
  if (flat != null) return flat;
  for (const t of RULES.payouts.sendCost.tiers) if (sentNgn <= t.upTo) return t.cost;
  return RULES.payouts.sendCost.above;
}

/**
 * What it costs to send a payout of `amountNgn` (the seller's money before this charge) to their bank account.
 * The seller pays it: the transfer is the amount less this. PAYOUT_SEND_COST_NGN, when set, is one flat charge that
 * replaces the tiers.
 */
export const payoutSendCost = (amountNgn: number): number => sendCostFor(amountNgn, flatSendCost(process.env.PAYOUT_SEND_COST_NGN));

/** The same charge when unused money goes back to a buyer. REFUND_SEND_COST_NGN, when set, replaces the tiers. */
export const refundSendCost = (amountNgn: number): number => sendCostFor(amountNgn, flatSendCost(process.env.REFUND_SEND_COST_NGN));
/** The charge behind a refund of `sentNgn` that was already worked out, so a later run reads the same figures. */
export const refundSendCostOfSent = (sentNgn: number): number => sendCostOfSent(sentNgn, flatSendCost(process.env.REFUND_SEND_COST_NGN));

/** True when [nowMs] falls in quiet hours, Lagos time (UTC+1, no daylight saving). */
export function inQuietHours(nowMs: number) {
  const hour = new Date(nowMs + 3_600_000).getUTCHours();
  const { quietFromHour: from, quietToHour: to } = RULES.comeBack;
  return from > to ? hour >= from || hour < to : hour >= from && hour < to;
}

/**
 * Back-3-Reminders: whether a suggestion may go out now. Only when the person has suggestions on, outside quiet hours
 * (when they keep quiet hours on), and when fewer than the daily number went out since Lagos midnight.
 */
export function suggestionMaySend(o: { nowMs: number; suggestions: boolean; quietHours: boolean; sentToday: number }) {
  return o.suggestions && !(o.quietHours && inQuietHours(o.nowMs)) && o.sentToday < RULES.comeBack.suggestionsPerDay;
}
