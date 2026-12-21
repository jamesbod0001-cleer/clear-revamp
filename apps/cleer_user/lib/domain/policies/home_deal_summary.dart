import 'package:cleer_core/cleer_core.dart';

/// Where an open deal sits on Home's stage row.
enum HomeDealStage { agreed, held, toCheck, dispute }

/// The stage an open deal is shown under, or null for a deal that is not open (draft, finished or called off).
HomeDealStage? homeDealStage(AgreementStatus? status) => switch (status) {
      AgreementStatus.awaitingRecipient || AgreementStatus.awaitingFunding => HomeDealStage.agreed,
      AgreementStatus.funded || AgreementStatus.inProgress || AgreementStatus.processingRelease => HomeDealStage.held,
      AgreementStatus.readyForRelease => HomeDealStage.toCheck,
      AgreementStatus.disputed => HomeDealStage.dispute,
      _ => null,
    };

/// True once the buyer's money is held for the deal. Awaiting acceptance or payment is not evidence that money is held.
bool agreementHoldsMoney(AgreementStatus? status) => const {
      AgreementStatus.funded,
      AgreementStatus.inProgress,
      AgreementStatus.readyForRelease,
      AgreementStatus.processingRelease,
      AgreementStatus.disputed,
    }.contains(status);

/// Home's figures for the user's open deals, split by which side of each deal they are on.
class HomeDealSummary {
  const HomeDealSummary({
    this.paidByYou = 0,
    this.paidDealCount = 0,
    this.comingToYou = 0,
    this.stages = const {},
  });

  /// Money the user paid that is still held: it moves only when they confirm.
  final double paidByYou;

  /// How many deals [paidByYou] is spread over.
  final int paidDealCount;

  /// Money held for deals the user is selling in: theirs once the buyer confirms, not paid out yet.
  final double comingToYou;

  /// Open deals counted by stage. A stage with no deals has no entry.
  final Map<HomeDealStage, int> stages;

  int stageCount(HomeDealStage stage) => stages[stage] ?? 0;

  int get openDealCount => stages.values.fold(0, (total, count) => total + count);
}

/// Splits the money held across [agreements] by the side [userId] is on, and counts the open deals by stage.
///
/// [heldAmount] gives what is still held for a deal: a staged deal holds only its unreleased stages. Without it the
/// deal's full amount is used. A deal where the user is not known to be the seller counts as paid by them, so the
/// total never drops to zero just because the profile has not loaded.
HomeDealSummary summariseHomeDeals(
  Iterable<Agreement> agreements,
  String? userId, {
  double Function(Agreement agreement)? heldAmount,
}) {
  var paidByYou = 0.0;
  var comingToYou = 0.0;
  var paidDealCount = 0;
  final stages = <HomeDealStage, int>{};
  for (final agreement in agreements) {
    final stage = homeDealStage(agreement.status);
    if (stage != null) stages[stage] = (stages[stage] ?? 0) + 1;
    if (!agreementHoldsMoney(agreement.status)) continue;
    final held = heldAmount == null ? agreement.amount : heldAmount(agreement);
    final isSeller = userId != null && (agreement.recipientId ?? agreement.recipient?.id) == userId;
    // Money the buyer has already released is on its way to the seller. It is still coming to the seller, but it is
    // no longer "yours until you confirm", so it leaves the buyer's protected total.
    if (!isSeller && agreement.status == AgreementStatus.processingRelease) continue;
    if (isSeller) {
      comingToYou += held;
    } else {
      paidByYou += held;
      paidDealCount++;
    }
  }
  return HomeDealSummary(paidByYou: paidByYou, paidDealCount: paidDealCount, comingToYou: comingToYou, stages: stages);
}
