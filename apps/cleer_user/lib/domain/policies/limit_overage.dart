import 'package:cleer_core/models/v5/v5_models.dart';

/// Edge-Limit-Mid: how a deal sits against what is left of the account limit. [fits] is the most, in whole naira,
/// that one deal could be and still be accepted now (an unverified account must stay below what is left, the others
/// may reach it); [overBy] is the rest. Mirror: amplify/functions/shared/limits.ts limitOverage.
class LimitOverage {
  const LimitOverage({required this.amount, required this.fits, required this.overBy});
  final double amount, fits, overBy;
  bool get over => overBy > 0;

  /// A split into a deal that fits now and one for the rest, when part of it fits at all.
  bool get canSplit => over && fits > 0;
}

/// Edge-Limit-Mid "accept anyway": whether the seller is offered it. The server decides (over-limit-hold.ts
/// overLimitOffer, the mirror): something is over, the limit is above nothing (not where ID is required first), the part
/// over is at most one day's limit, and the deal is paid in one go, not in stages. Their whole payout then waits.
bool canAcceptOverLimit(AccountLimit limit, LimitOverage o, {required bool staged}) =>
    o.over && limit.limit > 0 && o.overBy <= limit.limit && !staged;

LimitOverage limitOverage(AccountLimit limit, double amount) {
  final total = (amount * 100).round();
  final left = (limit.remaining * 100).round();
  final room = limit.tier == KycTier.phone ? left - 1 : left;
  final fitsKobo = room <= 0 ? 0 : room - room % 100;
  final fits = total <= fitsKobo ? total : fitsKobo;
  return LimitOverage(amount: total / 100, fits: fits / 100, overBy: (total - fits) / 100);
}
