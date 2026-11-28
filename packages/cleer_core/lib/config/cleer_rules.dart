// v6 · single source of truth for product rules.
// Mirror: amplify/functions/shared/rules.ts and web/src/rules.js. Change all three together.

/// Account tiers. Limits are lifetime account limits, not per transaction.
enum KycTierRule { phone, id, business }

abstract final class CleerRules {
  // Account limits (₦, lifetime per account)
  static const int limitPhone = 10000;
  static const int limitId = 1000000;
  static const int limitBusiness = 20000000;
  static int limitFor(KycTierRule t) => switch (t) {
        KycTierRule.phone => limitPhone,
        KycTierRule.id => limitId,
        KycTierRule.business => limitBusiness,
      };

  // Fees
  static const double gatewayFeeRate = 0.02;
  static const double cleerServiceFeeRate = 0.0;
  static const double silverCashbackRate = 0.10;
  static const double goldCashbackRate = 0.25;

  // Inspection windows (buyer's time to report a problem after proof of delivery)
  static const Duration inspectionStandard = Duration(hours: 24);
  static const Duration inspectionPerishable = Duration(hours: 2);
  static const Duration inspectionGold = Duration(hours: 12);
  static const Duration milestoneSilence = Duration(hours: 72);

  // Disputes, refunds, payouts
  static const Duration disputeResponse = Duration(hours: 48);
  static const Duration disputeDecision = Duration(hours: 72);
  static const Duration newPayoutBankHold = Duration(hours: 24);
  static const int mutualCancelReviewAbove = 50000;

  // v7 · cancellation (mirror of amplify/functions/shared/rules.ts RULES.cancellation)
  static const Duration sellerAcceptWindow = Duration(hours: 72);
  static const Duration payAfterAcceptWindow = Duration(hours: 48);
  static const Duration cancelRequestReply = Duration(hours: 24);
  static const int defaultDeliveryDays = 5;
  static const Duration deliveryGrace = Duration(hours: 48);
  static const double payoutNameMatchMin = 0.85;

  // Growth
  static const int referralReward = 1000;
  static const int referralMinTransaction = 10000;
  static const int referralFriendDiscount = 500;

  // Guarantee: the most Cleer repays on one deal when the buyer or seller followed the steps.
  static const int guaranteeCapPerDeal = 2000000;

  // Diaspora
  static const int bankCheckAmount = 50;

  // Feature flags
  static const bool walletEnabled = false;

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
