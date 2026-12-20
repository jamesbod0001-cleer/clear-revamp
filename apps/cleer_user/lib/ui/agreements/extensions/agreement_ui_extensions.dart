import 'package:cleer/domain/policies/agreement_action_policy.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

extension AgreementUIExtensions on Agreement {
  bool get isDisputed =>
      status == AgreementStatus.disputed ||
      activeMilestoneStatus?.toUpperCase() == 'DISPUTED';

  /// FIX (gap 01): closed states are first-class, not "Unknown".
  bool get isClosed =>
      status == AgreementStatus.cancelled ||
      status == AgreementStatus.rejected ||
      status == AgreementStatus.released;

  bool get isPending =>
      status == AgreementStatus.awaitingRecipient ||
      status == AgreementStatus.awaitingFunding;

  Color getStatusPillColor(BuildContext context) {
    if (isDisputed) return context.color.errorLight;
    switch (status) {
      case AgreementStatus.draft:
      case AgreementStatus.awaitingRecipient:
      case AgreementStatus.awaitingFunding:
        return context.color.warningLight;
      case AgreementStatus.funded:
      case AgreementStatus.inProgress:
      case AgreementStatus.readyForRelease:
      case AgreementStatus.processingRelease:
        return context.color.infoLight;
      case AgreementStatus.released:
        return context.color.successLight;
      case AgreementStatus.disputed:
        return context.color.errorLight;
      case AgreementStatus.rejected:
      case AgreementStatus.cancelled:
        return context.color.grayComponent;
    }
  }

  Color getStatusTextColor(BuildContext context) {
    if (isDisputed) return context.color.error;
    switch (status) {
      case AgreementStatus.draft:
      case AgreementStatus.awaitingRecipient:
      case AgreementStatus.awaitingFunding:
        return context.color.warning;
      case AgreementStatus.funded:
      case AgreementStatus.inProgress:
      case AgreementStatus.readyForRelease:
      case AgreementStatus.processingRelease:
        return context.color.info;
      case AgreementStatus.released:
        return context.color.success;
      case AgreementStatus.disputed:
        return context.color.error;
      case AgreementStatus.rejected:
      case AgreementStatus.cancelled:
        return context.color.grey800;
    }
  }

  /// The status pill. Before payment it says what is being waited for: the other person's yes (by who has to give
  /// it; "Waiting for you" when [me] is that person), then the buyer's payment.
  String getStatusText(BuildContext context, {String? me}) {
    final l10n = AppLocalizations.of(context)!;
    if (isDisputed) return l10n.inDispute;
    switch (status) {
      case AgreementStatus.draft:
        return l10n.pending;
      case AgreementStatus.awaitingRecipient:
        // The person who did not make the deal accepts it.
        final sellerAccepts = initiatorRole == InitiatorRole.sender;
        final accepter = sellerAccepts ? (recipientId ?? recipient?.id) : (senderId ?? sender?.id);
        if (me != null && accepter == me) return l10n.waitingForYou;
        return sellerAccepts ? l10n.statusWaitingSeller : l10n.statusWaitingBuyer;
      case AgreementStatus.awaitingFunding:
        return l10n.waitingForPayment;
      case AgreementStatus.funded:
      case AgreementStatus.inProgress:
      case AgreementStatus.readyForRelease:
        return l10n.fundsHeld;
      case AgreementStatus.processingRelease:
        // Released by the buyer: no longer held, on its way to the seller's bank.
        return me != null && (recipientId ?? recipient?.id) == me ? l10n.statusPayoutOnItsWay : l10n.statusPayingSeller;
      case AgreementStatus.released:
        return l10n.released;
      case AgreementStatus.disputed:
        return l10n.inDispute;
      case AgreementStatus.cancelled:
        return l10n.cancelled; // NEW key
      case AgreementStatus.rejected:
        return l10n.declined; // NEW key
    }
  }

  /// Short line explaining a closed agreement, shown on cards and details.
  String? getClosedReason(BuildContext context, {required User? currentUser}) {
    final l10n = AppLocalizations.of(context)!;
    final byMe = lastUpdatedBy != null && lastUpdatedBy == currentUser?.id;
    final peerId = isSentBy(currentUser) ? (recipientId ?? recipient?.id) : (senderId ?? sender?.id);
    final byPeer = peerId != null && lastUpdatedBy == peerId;
    switch (status) {
      case AgreementStatus.cancelled:
        return byMe ? l10n.cancelledByYou : byPeer ? l10n.cancelledByName(counterpartyName(currentUser)) : l10n.cancelled;
      case AgreementStatus.rejected:
        return byMe ? l10n.declinedByYou : byPeer ? l10n.declinedByName(counterpartyName(currentUser)) : l10n.declined;
      default:
        return null;
    }
  }

  String getDisplayTitle(BuildContext context, {required User? currentUser}) {
    final l10n = AppLocalizations.of(context)!;
    final partnerName = counterpartyName(currentUser);
    switch (status) {
      case AgreementStatus.draft:
      case AgreementStatus.awaitingRecipient:
        return l10n.awaitingAcceptanceStatus(description);
      case AgreementStatus.awaitingFunding:
        return l10n.awaitingPaymentStatus(description);
      default:
        return partnerName.isEmpty ? description : l10n.agreementWith(partnerName);
    }
  }

  String counterpartyName(User? user) {
    final isBuyer = user?.id == (senderId ?? sender?.id);
    final name = isBuyer ? (recipientName ?? recipient?.fullName) : (senderName ?? sender?.fullName);
    if (name?.trim().isNotEmpty == true) return name!.trim();
    final peerId = isBuyer ? (recipientId ?? recipient?.id) : (senderId ?? sender?.id);
    return isBuyer ? (peerId == null ? 'Seller not joined yet' : 'Seller') : (peerId == null ? 'Buyer not joined yet' : 'Buyer');
  }

  User? counterparty(User? currentUser) {
    if (currentUser == null) return null;
    return currentUser.id == (senderId ?? sender?.id) ? recipient : sender;
  }

  bool isSentBy(User? u) => u != null && (senderId ?? sender?.id) == u.id;
  bool isReceivedBy(User? u) => u != null && (recipientId ?? recipient?.id) == u.id;

  /// Single source of truth for "Action required" (previously inline in getActionWidget).
  bool needsActionFrom(User? currentUser) {
    if (currentUser == null || isClosed || isDisputed) return false;
    final isSender = isSentBy(currentUser);
    final isRecipient = isReceivedBy(currentUser);

    // The same rule Home uses: whoever must accept, or the buyer once it is time to pay (even if they started it).
    if (pendingAgreementNeedsAction(this, currentUser.id)) return true;
    if (status == AgreementStatus.readyForRelease && isSender) return true;

    final sellerActs = paidAgreementSellerActs(this);
    if (sellerActs != null) return sellerActs ? isRecipient : isSender;
    return false;
  }

  bool isAwaitingResponseFor(User? currentUser) =>
      pendingAgreementAwaitsOtherParty(this, currentUser?.id);

  Widget getActionWidget(BuildContext context, {required User? currentUser}) {
    if (currentUser == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;

    if (needsActionFrom(currentUser)) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        Text(
          l10n.actionRequired,
          style: const TextStyle(fontSize: 13, height: 1.3, color: AppColors.brandDeep, decoration: TextDecoration.underline, decorationStyle: TextDecorationStyle.dotted, decorationColor: AppColors.brandDeep),
        ),
        const Gap(4),
        const PhosphorIcon(PhosphorIconsBold.arrowRight, size: 13, color: AppColors.brandDeep),
      ]);
    }

    if (isAwaitingResponseFor(currentUser)) {
      return Text(l10n.awaitingResponse, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.warning));
    }

    final closedReason = getClosedReason(context, currentUser: currentUser);
    if (closedReason != null) {
      return Text(closedReason,
          style: context.typo.bodySmall.copyWith(color: context.color.grey600));
    }
    return const SizedBox.shrink();
  }

  DateTime? get dueDate => switch (disbursementType) {
        DisbursementType.oneTime => expectedReleaseDate,
        DisbursementType.milestones => activeMilestoneExpectedReleaseDate,
      };

  /// Time left before funds auto-release (gap 03). Null when not applicable.
  Duration? autoReleaseRemaining(DateTime now) {
    final at = releaseEligibleAt;
    if (at == null || isClosed || isDisputed) return null;
    final left = at.difference(now);
    return left.isNegative ? Duration.zero : left;
  }
}

extension AgreementDisputeCategoryExtension on Agreement {
  DisputeReasonCategory get reportIssueCategory {
    if (category == AgreementCategory.physicalGoods) return DisputeReasonCategory.products;
    if (category.isService &&
        disbursementType == DisbursementType.milestones) {
      return DisputeReasonCategory.milestones;
    }
    return DisputeReasonCategory.services;
  }

  List<DisputeReason> get availableIssueReasons => DisputeReason.forCategory(reportIssueCategory);
}

// DisputeReasonUIExtension is unchanged — keep the existing implementation below this line.

extension DisputeReasonUIExtension on DisputeReason {
  String getLabel(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    switch (this) {
      case DisputeReason.itemNotReceived:
        return l10n.issueReasonItemNotReceived;
      case DisputeReason.itemDamaged:
        return l10n.issueReasonItemDamaged;
      case DisputeReason.wrongItemReceived:
        return l10n.issueReasonWrongItemReceived;
      case DisputeReason.itemSignificantlyDifferent:
        return l10n.issueReasonItemSignificantlyDifferent;
      case DisputeReason.deliveryIssue:
        return l10n.issueReasonDeliveryIssue;
      case DisputeReason.workNotDelivered:
        return l10n.issueReasonWorkNotDelivered;
      case DisputeReason.workIncomplete:
        return l10n.issueReasonWorkIncomplete;
      case DisputeReason.workDoesNotMatch:
        return l10n.issueReasonWorkDoesNotMatch;
      case DisputeReason.serviceDeadlineMissed:
      case DisputeReason.milestoneDeadlineMissed:
        return l10n.issueReasonServiceDeadlineMissed;
      case DisputeReason.paymentReleasedByMistake:
        return l10n.issueReasonPaymentReleasedByMistake;
      case DisputeReason.milestoneNotCompleted:
        return l10n.issueReasonMilestoneNotCompleted;
      case DisputeReason.milestoneDoesNotMatch:
        return l10n.issueReasonMilestoneDoesNotMatch;
      case DisputeReason.workRequiresRevisions:
        return l10n.issueReasonWorkRequiresRevisions;
      case DisputeReason.productOther:
      case DisputeReason.serviceOther:
      case DisputeReason.milestoneOther:
        return l10n.issueReasonOther;
    }
  }
}
