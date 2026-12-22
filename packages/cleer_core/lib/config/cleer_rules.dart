// v6 · single source of truth for product rules.
// Mirror: amplify/functions/shared/rules.ts and web/src/rules.js. Change all three together.

/// A trust band for pay codes (RULES.payCodes.bands in rules.ts).
enum PayCodeBand { atRisk, newAccount, building, good, excellent }

class PayCodeBandRule {
  const PayCodeBandRule(this.band, {required this.minTrust, required this.maxTrust, required this.maxPerBuyer, required this.photoAlways, required this.reviewAlways});
  final PayCodeBand band;
  final int minTrust, maxTrust;
  /// The most one buyer can pay into a code: null = only the account limit; 0 = no pay codes.
  final int? maxPerBuyer;
  final bool photoAlways, reviewAlways;
}

/// How Cleer's fee is worked out on one deal.
class FeePlan {
  const FeePlan({required this.id, required this.rate, this.flat = 0, this.min = 0, this.freeFirstDeals = 0, this.freeBelow = 0, this.cap, this.freePayouts = false});
  final String id;
  final double rate;
  /// Naira added to the rate part, and the least the fee can be (0 = none).
  final int flat, min;
  /// A seller's first deals at no fee.
  final int freeFirstDeals;
  /// Deals below this amount carry no fee (0 = none).
  final int freeBelow;
  /// The most the fee can be on one deal (null = no cap).
  final int? cap;
  /// Payouts to a bank carry no transfer charge; otherwise [CleerRules.payoutSendCost] applies.
  final bool freePayouts;

  /// The fee on a deal of [amount] for a seller who has completed [completedDeals] deals.
  double feeFor(num amount, {int completedDeals = 0}) {
    if (amount.isNaN || amount <= 0) return 0;
    if (completedDeals < freeFirstDeals) return 0;
    if (amount < freeBelow) return 0;
    final raw = ((amount * rate + flat) * 100).round() / 100;
    final fee = raw < min ? min.toDouble() : raw;
    final c = cap;
    return c != null && fee > c ? c.toDouble() : fee;
  }
}

/// Account tiers. Limits are what a person may pay or be paid in one Lagos day (CBN tiered KYC), not lifetime.
enum KycTierRule { phone, id, business }

abstract final class CleerRules {
  // Account limits (₦ a day per account). limitId: NIN or BVN (CBN Tier 1). limitBoth: NIN and BVN (Tier 2).
  // limitPhone is the testing allowance only: live accounts verify before their first transaction.
  static const int limitPhone = 50000;
  static const int limitId = 50000;
  static const int limitBoth = 200000;
  static const int limitBusiness = 20000000;
  static int limitFor(KycTierRule t) => switch (t) {
        KycTierRule.phone => limitPhone,
        KycTierRule.id => limitId,
        KycTierRule.business => limitBusiness,
      };

  // Back-3-Reminders: suggestions (dates, usual visits) never arrive in quiet hours (Lagos time), and at most this many
  // a day. Deal updates and security alerts always come through. Mirror: RULES.comeBack in rules.ts.
  static const int quietFromHour = 21;
  static const int quietToHour = 7;
  static const int suggestionsPerDay = 1;

  /// A seller's listing with this many or fewer left is "running low" on Reminders.
  static const int lowStockAt = 3;

  /// Home "Buy again": how many of someone's newest finished deals are checked, and how many shop orders are offered.
  /// Mirror: RULES.comeBack.buyAgainCandidates and buyAgainShown.
  static const int buyAgainCandidates = 12;
  static const int buyAgainShown = 3;

  /// Home "Pay again": how many people (finished cleanly, newest first) are offered. Mirror: RULES.comeBack.payAgainShown.
  static const int payAgainShown = 3;

  /// True when [hour] (0–23, Lagos time) is in quiet hours.
  static bool inQuietHours(int hour) =>
      quietFromHour > quietToHour ? hour >= quietFromHour || hour < quietToHour : hour >= quietFromHour && hour < quietToHour;

  // Fees
  // The Cleer fee (rules.ts fees, gatewayFeeFor): a rate plus a flat part, never below feeMin or above feeCap.
  static const double gatewayFeeRate = 0.025;
  static const int feeFlat = 150;
  static const int feeMin = 250;
  static const int feeCap = 5000;
  /// The Cleer fee on a deal of [amount] (item plus delivery), to the kobo. Mirrors gatewayFeeFor in rules.ts.
  static double feeFor(num amount) {
    if (amount.isNaN || amount <= 0) return 0;
    final fee = ((amount * gatewayFeeRate + feeFlat) * 100).round() / 100;
    return fee < feeMin ? feeMin.toDouble() : fee > feeCap ? feeCap.toDouble() : fee;
  }
  /// A card issued outside Nigeria: the buyer pays everything above [gatewayFeeRate] (rules.ts fees.internationalCardRate).
  static const double internationalCardRate = 0.048;

  // Parcels shipped abroad (rules.ts RULES.international)
  static const int internationalDeliveryDays = 21;
  static const Duration internationalInspection = Duration(hours: 72);
  static const int internationalMaxDeliveryDays = 90;
  static const double cleerServiceFeeRate = 0.0;
  static const double silverCashbackRate = 0.10;
  static const double goldCashbackRate = 0.25;

  // Inspection windows (buyer's time to report a problem after proof of delivery)
  static const Duration inspectionStandard = Duration(hours: 24);
  static const Duration inspectionPerishable = Duration(hours: 2);
  static const Duration inspectionGold = Duration(hours: 12);
  // After the buyer gives the delivery code (RULES.inspection.codeMs / codePerishableMs in rules.ts).
  static const Duration inspectionCode = Duration(hours: 1);
  static const Duration inspectionCodePerishable = Duration(minutes: 30);
  static const Duration milestoneSilence = Duration(hours: 72);

  // When a payment goes wrong (rules.ts RULES.paymentIssues). An underpaid transfer is held this long for the rest; a
  // bank debit that hasn't reached Cleer is watched this long; a reversed card payment can be paid again within this.
  static const Duration underpaidTopUp = Duration(hours: 48);
  static const Duration debitWatch = Duration(hours: 24);
  static const Duration reversalRepay = Duration(hours: 24);
  static const int overpaidRefundWorkingDays = 1;
  /// A USSD session closes after about this long.
  static const int ussdSessionSeconds = 30;

  // At the door (amplify/functions/shared/door-outcome.ts). Refusal reasons that are the seller's fault: the buyer is
  // refunded in full, through a dispute (money held). The buyer's own choice: the delivery fee is kept out of the
  // refund once a rider or courier picked the parcel up. "Late" counts only this long after the promised time.
  static const List<String> refusalSellerFault = ['WRONG_ITEM', 'DAMAGED', 'NOT_AS_DESCRIBED', 'LATE'];
  static const List<String> refusalBuyerChoice = ['CHANGED_MIND', 'NOT_HOME', 'NO_REASON'];
  static const Duration refusalLateAfter = Duration(hours: 24);
  static bool refusalIsSellerFault(String reason) => refusalSellerFault.contains(reason);
  /// "What arrived?" is offered only on an order with at least this many items.
  static const int partAcceptMinItems = 2;

  // Disputes, refunds, payouts
  static const Duration disputeResponse = Duration(hours: 48);
  static const Duration disputeDecision = Duration(hours: 72);
  /// A seller's first bank account waits this long before its first payout.
  static const Duration newPayoutBankHold = Duration(hours: 1);
  /// A bank added to an account that already had one, or any new bank after a password reset.
  static const Duration changedPayoutBankHold = Duration(hours: 24);
  static const int mutualCancelReviewAbove = 50000;

  /// How often an open app re-checks that this device is still signed in (it also checks each time the app is
  /// reopened). "Sign out" on Signed-in devices takes effect on the other device at its next check, not up to an
  /// hour later. App-only: the server has no part in this timing.
  static const Duration sessionRecheck = Duration(minutes: 5);

  /// How often an open Home asks whether the team has posted a notice for everyone (slow banks, late codes). One
  /// small request; a notice is also read whenever Home opens.
  static const Duration noticeRecheck = Duration(minutes: 15);

  /// Keeping screens up to date without wasting data. Changes are pushed to the app over one live connection, and a
  /// screen re-reads when one arrives. A timer is only a safety net for a missed push: every [liveSafetyNet] while the
  /// live connection is down, and every [liveSafetyNetConnected] while it is up. App-only timings.
  static const Duration liveSafetyNet = Duration(seconds: 60);
  static const Duration liveSafetyNetConnected = Duration(minutes: 5);

  /// An email code sent less than this long ago is not sent again when the "check your email" page opens. Adding an
  /// email already sends one, and every extra send counts towards the sign-in service's limit on codes.
  static const Duration emailCodeReuse = Duration(seconds: 60);

  /// Things a screen reads once (money on its way, a shop's links, cancel choices) are read again after a change is
  /// pushed. Several changes usually arrive together, so the screen waits this long and reads once.
  static const Duration rereadWait = Duration(seconds: 2);

  /// The smallest deal one person can start with another, and the smallest price a seller can propose
  /// (rules.ts RULES.minDealAmount).
  static const int minDealAmount = 1500;

  // Bank transfer charge on a payout (rules.ts RULES.payouts.sendCost). The seller pays it: it is taken from the
  // money sent to their bank account. By the amount actually sent: up to ₦5,000, up to ₦50,000, above that.
  static const int payoutSendCostSmallUpTo = 5000;
  static const int payoutSendCostSmall = 10;
  static const int payoutSendCostMediumUpTo = 50000;
  static const int payoutSendCostMedium = 25;
  static const int payoutSendCostLarge = 50;

  /// The bank transfer charge taken from a payout of [amount] (the seller's money before this charge).
  /// Mirrors `payoutSendCost` in rules.ts: the tier is the one the transfer itself falls in, so ₦5,005 is sent as
  /// ₦4,995 and costs ₦10.
  static double payoutSendCost(num amount) {
    if (amount.isNaN || amount <= 0) return 0;
    if (_kobo(amount - payoutSendCostSmall) <= payoutSendCostSmallUpTo) return payoutSendCostSmall.toDouble();
    if (_kobo(amount - payoutSendCostMedium) <= payoutSendCostMediumUpTo) return payoutSendCostMedium.toDouble();
    return payoutSendCostLarge.toDouble();
  }

  static double _kobo(num v) => (v * 100).round() / 100;

  // v7 · cancellation (mirror of amplify/functions/shared/rules.ts RULES.cancellation)
  static const Duration sellerAcceptWindow = Duration(hours: 72);
  static const Duration payAfterAcceptWindow = Duration(hours: 48);
  static const Duration cancelRequestReply = Duration(hours: 24);
  static const int defaultDeliveryDays = 5;
  static const Duration deliveryGrace = Duration(hours: 48);
  static const double payoutNameMatchMin = 0.85;
  static const Duration payAfterAcceptAbroad = Duration(hours: 72);
  static const Duration openLinkAcceptWindow = Duration(hours: 24);
  static const Duration bankDealAcceptWindow = Duration(hours: 48);
  static const Duration priceProposalAnswer = Duration(hours: 72);

  // Release and delivery (rules.ts RULES.release, RULES.delivery)
  static const Duration releaseCoolOff = Duration(hours: 2);
  /// A problem can be reported in the pause after a release until this long before the payout is due (reportCutoffMs).
  static const Duration releaseReportCutoff = Duration(minutes: 10);
  static const Duration extraCheckTime = Duration(hours: 24);
  static const Duration courierQuoteHold = Duration(minutes: 30);
  static const int riderLinkDays = 7;
  /// Complaint board (rules.ts complaints): a person replies within this many working days; resolved within these days.
  static const int complaintReplyWorkingDays = 1;
  static const int complaintResolveDays = 14;
  /// Edge-Del-Lost (rules.ts delivery.courierFindMs): hours the courier has to find a parcel after it went quiet.
  static const int courierFindHours = 72;
  /// Edge-Del-Return (rules.ts returns.sellerPayMs): hours a seller has to pay the return courier.
  static const int returnSellerPayHours = 48;
  /// rules.ts returns.priceMarginPercent: added to a seller's return courier payment; the unused part goes back.
  static const int returnPriceMarginPercent = 10;
  /// The buyer is told once that the rider is close: within this many minutes at this city speed (rider-near.ts).
  static const int riderNearMinutes = 5;
  static const int riderCitySpeedKmh = 20;

  // Made-to-order deposits and jobs in stages (rules.ts RULES.orders; logic in config/order_terms.dart and
  // shared/order-terms.ts). The usual deposit for each kind of order is in [OrderKind]; the seller can change it.
  /// The lowest price a shop listing (a service on a price list included) can have, in naira. Mirrors RULES.orders.listingMinPrice.
  static const double listingMinPrice = 100;
  /// A new shop: until the seller completes [newSellerDeals] deals, one order's items cost at most
  /// [newSellerOrderCap] naira. Mirrors RULES.orders.newSellerDeals / newSellerOrderCapNgn.
  static const int newSellerDeals = 3;

  /// A shop's name: its length, and how many days pass between changes. Mirrors RULES.storefront.
  static const int shopNameMin = 3;
  static const int shopNameMax = 40;
  static const int shopNameChangeDays = 30;

  /// The most follow-up questions Ava asks about one listing description. Mirrors RULES.ava.listingQuestions.
  static const int avaListingQuestions = 5;

  /// Import products: the most pictures chosen at one go. Mirrors RULES.import.maxPictures.
  static const int importMaxPictures = 10;

  static const int newSellerOrderCap = 50000;
  /// A shop's own delivery fee on a listing, at most (RULES.orders.listingOwnDeliveryFeeMax), and how many days ahead.
  static const double listingOwnDeliveryFeeMax = 5000;
  static const int listingOwnDeliveryDaysMax = 7;
  /// A service's call-out fee, at most (RULES.orders.listingCallOutFeeMax).
  static const double listingCallOutFeeMax = 50000;
  static const List<int> depositPercentChoices = [30, 50, 70];
  /// The usual deposit by kind of order (config/order_terms.dart OrderKind). Kinds paid in parts are not listed.
  static const Map<String, int> depositDefaultPercent = {
    'cake': 50, 'photoVideo': 50, 'rentals': 50, 'other': 50, 'makeup': 30, 'entertainment': 30, 'hair': 20,
  };
  static const int depositPercentMin = 10;
  static const int depositPercentMax = 90;
  /// How many days before the collection date the seller starts (and the deposit stage falls due).
  static const List<int> depositStartDayChoices = [2, 3];
  static const int depositStartDaysMax = 3;
  /// Sellers with a trust score this high ("Excellent") may start, and ask for the deposit, earlier.
  static const int depositEarlyStartTrustMin = 85;
  static const int depositStartDaysMaxExcellent = 7;
  /// The customer is reminded this many days before collection to bring the balance.
  static const int depositReminderDaysBefore = 1;
  /// After the collection time passes by this much, the seller is shown the "didn't come" steps.
  static const Duration collectionLateAfter = Duration(hours: 2);
  /// The order stays open for a late customer until this hour (Lagos time) on the collection day.
  static const int collectionHoldUntilHour = 18;
  /// Dep-7: how many times Cleer messages a customer who hasn't collected (server: RULES.orders.noShowNudges).
  static const int noShowNudges = 3;
  /// An event paid in three parts: the share of the total in each part, and its dates counted back from the event.
  static const List<int> eventPartPercents = [20, 50, 30];
  static const int eventDepositHoldDays = 7;
  static const int eventShoppingDueDaysBefore = 4;
  static const int eventShoppingReleaseDaysBefore = 3;
  static const int eventBalanceDueDaysBefore = 2;
  /// Cancelling an event before its deposit is released: the seller keeps this share of the deposit for their time.
  static const int eventEarlyCancelKeepPercent = 10;
  /// A job in stages (tailoring, aso-ebi): the share of the price in each stage.
  static const List<int> tailorStagePercents = [40, 32, 28];
  /// The seller is reminded this many days before a job is due; the customer is told if it runs late.
  static const int jobReminderDaysBefore = 3;
  /// A service booking: when no problem is reported, the money is the seller's this long after the booking time.
  static const Duration serviceAutoReleaseAfterBooking = Duration(hours: 2);
  /// A booked customer who doesn't come: the seller can claim this share of the price, once this long after the
  /// booking time; Cleer decides if the customer disagrees. Mirrors shared/booking-no-show.ts.
  static const int bookingNoShowPercent = 30;
  static const Duration bookingNoShowWait = Duration(minutes: 30);
  /// Svc-6: the customer's 4-digit service code. Wrong tries before it locks, how long it locks, how long a code lasts.
  static const int serviceCodeAttempts = 5;
  static const Duration serviceCodeLock = Duration(minutes: 30);
  static const Duration serviceCodeValid = Duration(hours: 72);
  // Cleer agents: people who help a seller set up in person. The programme is not live yet; the agent screens use these.
  /// How long a seller's yes lets an agent help on their account, unless the seller taps Stop first.
  static const Duration agentAccess = Duration(hours: 2);
  /// A seller an agent set up with no deal after this many days goes on the agent's follow-up list.
  static const int agentFollowUpDays = 7;
  /// The seller's first test deal during set-up, refunded straight after.
  static const int agentTestDealAmount = 100;
  /// The agent ID's check numbers change this often, so a photo of the card is useless.
  static const Duration agentCodeStep = Duration(minutes: 1);

  // Sign-up codes
  // A Nigerian line with Do Not Disturb switched on can drop texts from businesses. Every network takes requests on
  // the regulator's shortcode. The keyword that lets all messages through is the regulator's below unless the
  // network has its own (config/nigerian_networks.dart).
  static const String dndShortcode = '2442';
  static const String dndAllowKeyword = 'ALLOW';

  // Security
  // Money a buyer releases in this time after replacing a forgotten password is sent once the time is up.
  // Mirror of RULES.security.passwordResetReleaseWaitMs (amplify/functions/shared/rules.ts).
  static const Duration passwordResetReleaseWait = Duration(hours: 24);

  // Growth
  static const int referralReward = 1000;
  static const int referralMinTransaction = 10000;
  static const int referralFriendDiscount = 500;

  // Pay codes (Pay via Cleer button, QR and typed code). Examples for the risk team to set.
  // Mirror: RULES.payCodes in amplify/functions/shared/rules.ts. Logic: config/pay_code_guard.dart.
  static const int payCodePhotoAbove = 250000;
  static const int payCodeReportsToPause = 3;
  static const Duration payCodeProofCodeLife = Duration(minutes: 30);
  static const Duration payCodeReviewTarget = Duration(hours: 1);
  static const int payCodeReviewOpensHour = 8;
  static const int payCodeReviewClosesHour = 20;
  static const List<PayCodeBandRule> payCodeBands = [
    PayCodeBandRule(PayCodeBand.atRisk, minTrust: 0, maxTrust: 39, maxPerBuyer: 0, photoAlways: false, reviewAlways: true),
    PayCodeBandRule(PayCodeBand.newAccount, minTrust: 0, maxTrust: 100, maxPerBuyer: 50000, photoAlways: false, reviewAlways: false),
    PayCodeBandRule(PayCodeBand.building, minTrust: 40, maxTrust: 59, maxPerBuyer: 150000, photoAlways: false, reviewAlways: true),
    PayCodeBandRule(PayCodeBand.good, minTrust: 60, maxTrust: 79, maxPerBuyer: 500000, photoAlways: false, reviewAlways: false),
    PayCodeBandRule(PayCodeBand.excellent, minTrust: 80, maxTrust: 100, maxPerBuyer: null, photoAlways: false, reviewAlways: false),
  ];
  static const List<String> payCodeSecondCheckWords = [
    'iphone', 'samsung', 'phone', 'laptop', 'macbook', 'playstation', 'ps5', 'xbox', 'car', 'toyota', 'lexus', 'honda',
    'generator', 'inverter', 'television', 'tv', 'camera', 'ipad', 'tablet',
  ];
  /// The most an open-amount payment link takes from one buyer (growth-action MAX_OPEN_LINK_AMOUNT).
  static const int openLinkMaxAmount = 500000;

  // Seller rewards for bringing buyers (rules.ts RULES.bringBuyers). Example figures.
  static const int bringFirstSaleFreeSales = 1;
  static const int bringMilestoneBuyers = 10;
  static const int bringMilestoneFreeSales = 10;
  static const int bringNewBuyerWindowDays = 30;
  static const int bringTellAgainDays = 30;

  // Fee plans. The fee charged today is [currentFeePlan] (the flat [gatewayFeeRate], what the backend charges).
  // [simpleFeePlanProposal] is the design's proposal, kept as data for the pricing decision; switching
  // [activeFeePlan] changes what the app shows, and the backend (rules.ts fees) must change with it.
  static const FeePlan currentFeePlan = FeePlan(id: 'standard', rate: gatewayFeeRate, flat: feeFlat, min: feeMin, cap: feeCap, freeFirstDeals: 1);
  static const FeePlan simpleFeePlanProposal =
      FeePlan(id: 'simple', rate: 0.015, freeFirstDeals: 5, freeBelow: 5000, cap: 5000, freePayouts: true);
  static const FeePlan activeFeePlan = currentFeePlan;

  // Guarantee: the most Cleer repays on one deal when the buyer or seller followed the steps.
  static const int guaranteeCapPerDeal = 2000000;

  // Diaspora
  static const int bankCheckAmount = 50;

  // Feature flags
  static const bool walletEnabled = false;

  /// Nigeria's dialling code: a phone-book number with no country code is read as Nigerian unless the phone says otherwise.
  static const String homeDialCode = '+234';

  /// Pay without an account (PayBtn-5/6/7): off until the server's GUEST_CHECKOUT_ENABLED is on and counsel has
  /// confirmed the licence questions. Switch both together.
  static const bool guestPayOn = bool.fromEnvironment('CLEER_GUEST_PAY', defaultValue: false);
  /// The day's limit without an account, as RULES.guestPay.perDay (CBN Tier 1).
  static const int guestPayPerDay = 30000;

  // Pricing proposals, built but switched off (RULES.proposals in amplify/functions/shared/rules.ts).
  /// Fee-2-Checkout: a buyer's first deals carry no Cleer fee ("Free · deal 3 of your first 5").
  static const bool firstDealsFreeOn = true;
  static const int firstDealsFreeCount = 1;
  /// Back-5-Level: levels by deals finished and Trust Score, with their perks.
  static const bool levelPerksOn = false;

  /// Window for a delivered physical item.
  /// - In person: zero (funds release the moment the buyer gives the handover code).
  /// - Perishable: 2h (never longer, even for Gold sellers).
  /// - Otherwise 24h, or 12h when the seller is Gold or Platinum.
  static Duration inspectionWindow({
    required String? deliveryMethod,
    required bool isPerishable,
    required bool sellerGoldOrAbove,
  }) {
    if (deliveryMethod == 'MEETUP') return Duration.zero;
    final base = sellerGoldOrAbove ? inspectionGold : inspectionStandard;
    return isPerishable && inspectionPerishable < base ? inspectionPerishable : base;
  }

  /// Reminder points measured as time LEFT in the window.
  static List<Duration> remindersFor(Duration window) => window <= inspectionPerishable
      ? const [Duration(hours: 1), Duration(minutes: 15)]
      : const [Duration(hours: 12), Duration(hours: 4), Duration(hours: 1)]
          .where((d) => d < window)
          .toList();
}

enum UrgencyPhase { calm, soon, urgent, paused, closed }

/// green > ½ window · amber ½ → ⅙ · red < ⅙ (24h → 12h / 4h; 2h → 1h / 20m).
UrgencyPhase urgencyPhase({required Duration left, required Duration window, bool paused = false}) {
  if (paused) return UrgencyPhase.paused;
  if (left <= Duration.zero) return UrgencyPhase.closed;
  final w = window.inSeconds <= 0 ? CleerRules.inspectionStandard.inSeconds : window.inSeconds;
  final l = left.inSeconds;
  if (l > w / 2) return UrgencyPhase.calm;
  if (l > w / 6) return UrgencyPhase.soon;
  return UrgencyPhase.urgent;
}

/// 0.0–1.0 share of the window still left (for the shrinking bar).
double windowFractionLeft({required Duration left, required Duration window}) {
  if (window.inSeconds <= 0) return 0;
  return (left.inSeconds / window.inSeconds).clamp(0.0, 1.0);
}

/// Lagos is UTC+1 all year (no DST).
DateTime toLagos(DateTime t) => t.toUtc().add(const Duration(hours: 1));
