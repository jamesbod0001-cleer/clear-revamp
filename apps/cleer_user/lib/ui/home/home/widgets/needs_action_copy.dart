import 'package:cleer/domain/policies/agreement_action_policy.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';

/// What the Home "Needs your action" row says for one deal: the step that is this person's, in plain words.
/// Covers every case [needsActionAgreements] can list, so a seller is never asked to pay and a buyer never to send.
(String head, String sub) needsActionCopy(Agreement a, String? me, {bool hideAmounts = false}) {
  final isBuyer = (a.senderId ?? a.sender?.id) == me;
  final other = (isBuyer ? a.recipientName ?? a.recipient?.fullName : a.senderName ?? a.sender?.fullName) ??
      (isBuyer ? tr.theSeller : tr.theBuyer);
  final first = other.split(' ').first;
  // On a shared phone the amounts on Home can be hidden; the line then still says what to do.
  String money(num v) => hideAmounts ? tr.amountHidden : naira(v);
  final amount = money(a.amount);
  final item = a.description.split(':').first;
  final service = a.category.isService;
  final iMadeIt = (a.initiatorId ?? a.initiator?.id) == me;
  final stage = a.activeMilestoneName;

  switch (a.status) {
    case AgreementStatus.readyForRelease:
      return service
          ? (tr.naWorkFinished(first, item), tr.naCheckWorkRelease(amount))
          : (tr.deliveredYour(other, a.description.split(',').first), tr.confirmReceiptToRelease(amount));
    case AgreementStatus.awaitingRecipient when !iMadeIt:
      // Invited: the buyer answers a seller's request, the seller answers a buyer's offer.
      return isBuyer
          ? (tr.requestedAmount(other, amount), service ? tr.fundToStartWork(item) : tr.naPayToLock(item))
          : (tr.naAcceptOffer(first), tr.naOfferSub(amount, item));
    case AgreementStatus.awaitingFunding when isBuyer:
      if (a.needsDeliveryAddress) return (tr.naAddAddressHead(first), tr.naAddAddressSub(first));
      if (a.hasDeliveryAddress && a.deliveryChoice == null) return (tr.naPricingHead(first), tr.naPricingSub);
      if (iMadeIt) return (tr.naPayHead(amount, other), tr.naPayToLock(item));
      if (a.initiatorRole == InitiatorRole.recipient) {
        return (tr.requestedAmount(other, amount), service ? tr.fundToStartWork(item) : tr.naPayToLock(item));
      }
      return (tr.naAcceptedPayHead(first, amount), tr.naPayToLock(item));
    case AgreementStatus.funded || AgreementStatus.inProgress:
      final sellerActs = paidAgreementSellerActs(a);
      if (sellerActs == true && !isBuyer) {
        if (!service) return (tr.naSendItemHead(first), tr.naSendItemSub(first, amount));
        if (a.disbursementType == DisbursementType.milestones) {
          return (tr.naFinishStageHead(stage ?? tr.naThisStage, first), tr.naFinishStageSub);
        }
        return (tr.naDoWorkHead(first), tr.naDoWorkSub(amount));
      }
      if (sellerActs == false && isBuyer) {
        if (service) {
          final stageAmount = money(a.activeMilestoneAmount ?? a.amount);
          return (tr.naApproveStageHead(stage ?? tr.naThisStage), tr.naApproveStageSub(first, stageAmount));
        }
        if (a.physicalDeliveryContext?.status == PhysicalDeliveryContextStatus.awaitingBuyerAcknowledgement) {
          return (tr.naCheckDetailsHead(first), tr.naCheckDetailsSub(item));
        }
        return (tr.naSentHead(first, item), tr.naSentSub);
      }
      break;
    default:
      break;
  }
  return (tr.requestedAmount(other, amount), service ? tr.fundToStartWork(item) : tr.naPayToLock(item));
}
