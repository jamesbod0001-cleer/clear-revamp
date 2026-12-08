import 'package:cleer_core/config/cleer_rules.dart';

/// Keeping pay codes honest: what a payment link's pay code, QR and Pay via Cleer button need before they open.
/// Mirror of amplify/functions/shared/pay-code-guard.ts (the server decides; the app shows the same answer).

enum PayCodeState { setup, proof, review, live, paused, rejected }

enum PayCodeBlocker { idNotVerified, noPayoutAccount, payoutNotInName, scoreTooLow, overLimit }

PayCodeState? payCodeStateFrom(String? raw) => switch (raw) {
      'SETUP' => PayCodeState.setup,
      'PROOF' => PayCodeState.proof,
      'REVIEW' => PayCodeState.review,
      'LIVE' => PayCodeState.live,
      'PAUSED' => PayCodeState.paused,
      'REJECTED' => PayCodeState.rejected,
      _ => null,
    };

PayCodeBlocker? payCodeBlockerFrom(String raw) => switch (raw) {
      'ID_NOT_VERIFIED' => PayCodeBlocker.idNotVerified,
      'NO_PAYOUT_ACCOUNT' => PayCodeBlocker.noPayoutAccount,
      'PAYOUT_NOT_IN_NAME' => PayCodeBlocker.payoutNotInName,
      'SCORE_TOO_LOW' => PayCodeBlocker.scoreTooLow,
      'OVER_LIMIT' => PayCodeBlocker.overLimit,
      _ => null,
    };

PayCodeBandRule payCodeBandRule(PayCodeBand band) => CleerRules.payCodeBands.firstWhere((b) => b.band == band);

/// A seller with no completed deal is new whatever their score; otherwise the score decides.
PayCodeBand payCodeBand({required int? trust, required int? completed}) {
  // No score worked out yet is not a low score: such a seller is treated as new (or building, with sales).
  final t = (trust ?? 0).clamp(0, 100);
  if (trust != null && t <= payCodeBandRule(PayCodeBand.atRisk).maxTrust) return PayCodeBand.atRisk;
  if ((completed ?? 0) < 1) return PayCodeBand.newAccount;
  if (trust == null) return PayCodeBand.building;
  for (final b in const [PayCodeBand.excellent, PayCodeBand.good, PayCodeBand.building]) {
    if (t >= payCodeBandRule(b).minTrust) return b;
  }
  return PayCodeBand.building;
}

bool needsSecondCheck(String? title) => (title ?? '')
    .toLowerCase()
    .split(RegExp('[^a-z0-9]+'))
    .any((w) => w.isNotEmpty && CleerRules.payCodeSecondCheckWords.contains(w));

class PayCodeGuard {
  const PayCodeGuard({required this.band, required this.maxPerBuyer, required this.blockers, required this.needsPhoto, required this.needsReview, required this.secondCheck});
  final PayCodeBand band;
  final int? maxPerBuyer;
  final List<PayCodeBlocker> blockers;
  final bool needsPhoto, needsReview, secondCheck;

  /// Where the code goes when the seller turns it on; [hasProof] is a live photo already taken for it.
  PayCodeState stateAfterTurnOn({required bool hasProof}) {
    if (blockers.isNotEmpty) return PayCodeState.setup;
    if (needsPhoto && !hasProof) return PayCodeState.proof;
    return needsReview ? PayCodeState.review : PayCodeState.live;
  }
}

/// [amount] null is an open-amount link: only the band's "photo always" asks for a photo there.
PayCodeGuard payCodeGuard({
  required int? trust,
  required int? completed,
  required bool idVerified,
  required bool hasPayoutAccount,
  required bool payoutInOwnName,
  required num? amount,
  String? title,
}) {
  final band = payCodeBand(trust: trust, completed: completed);
  final rule = payCodeBandRule(band);
  final max = rule.maxPerBuyer;
  final blockers = <PayCodeBlocker>[
    if (!idVerified) PayCodeBlocker.idNotVerified,
    if (!hasPayoutAccount) PayCodeBlocker.noPayoutAccount else if (!payoutInOwnName) PayCodeBlocker.payoutNotInName,
    if (max == 0) PayCodeBlocker.scoreTooLow else if (amount != null && max != null && amount > max) PayCodeBlocker.overLimit,
  ];
  final needsPhoto = rule.photoAlways || (amount != null && amount > CleerRules.payCodePhotoAbove);
  final second = needsSecondCheck(title);
  return PayCodeGuard(
    band: band,
    maxPerBuyer: max,
    blockers: blockers,
    needsPhoto: needsPhoto,
    needsReview: rule.reviewAlways || needsPhoto || second,
    secondCheck: second,
  );
}

/// A link made before pay codes has no state and stays open.
bool payCodeOpen(PayCodeState? state) => state == null || state == PayCodeState.live;

/// What buyers type: letters and digits only, in capitals.
String normalizePayCode(String raw) => raw.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
bool validPayCode(String code) => RegExp(r'^[A-Z]{2,6}[0-9]{2,3}$').hasMatch(code);

/// "HEAD45" read aloud: H-E-A-D-4-5.
String spokenPayCode(String code) => code.split('').join('-');

// ---------------- Early payout ----------------
enum EarlyPayoutBlocker { score, recentLostDispute, notBookedInCleer, overCap }

int earlyPayoutCap(String? level) => CleerRules.earlyPayoutCapByLevel[level] ?? CleerRules.earlyPayoutCapDefault;

class EarlyPayoutPlan {
  const EarlyPayoutPlan({required this.blockers, required this.early, required this.rest, required this.cap});
  final List<EarlyPayoutBlocker> blockers;
  final double early, rest;
  final int cap;
  bool get eligible => blockers.isEmpty;
}

/// Mirrors earlyPayoutPlan in pay-code-guard.ts.
EarlyPayoutPlan earlyPayoutPlan({
  required int? trust,
  required String? level,
  DateTime? lastLostDisputeAt,
  required DateTime now,
  required bool bookedInCleer,
  required num amount,
  required num outstanding,
}) {
  final early = (amount * CleerRules.earlyPayoutShare * 100).round() / 100;
  final cap = earlyPayoutCap(level);
  final lost = lastLostDisputeAt;
  return EarlyPayoutPlan(
    blockers: [
      if ((trust ?? 0) < CleerRules.earlyPayoutMinTrust) EarlyPayoutBlocker.score,
      if (lost != null && now.difference(lost) < const Duration(days: CleerRules.earlyPayoutCleanDisputeDays)) EarlyPayoutBlocker.recentLostDispute,
      if (!bookedInCleer) EarlyPayoutBlocker.notBookedInCleer,
      if (outstanding + early > cap) EarlyPayoutBlocker.overCap,
    ],
    early: early,
    rest: ((amount - early) * 100).round() / 100,
    cap: cap,
  );
}
