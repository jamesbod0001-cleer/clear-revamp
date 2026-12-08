import 'package:cleer_core/cleer_core.dart';

/// Acceptance belongs to the invited party; funding always belongs to the buyer.
bool pendingAgreementNeedsAction(Agreement agreement, String? userId) {
  if (userId == null) return false;
  return switch (agreement.status) {
    AgreementStatus.awaitingRecipient =>
      (agreement.initiatorId ?? agreement.initiator?.id) != userId &&
      [(agreement.senderId ?? agreement.sender?.id),
       (agreement.recipientId ?? agreement.recipient?.id)].contains(userId),
    AgreementStatus.awaitingFunding =>
      (agreement.senderId ?? agreement.sender?.id) == userId,
    _ => false,
  };
}

bool pendingAgreementAwaitsOtherParty(Agreement agreement, String? userId) {
  if (userId == null) return false;
  return switch (agreement.status) {
    AgreementStatus.awaitingRecipient =>
      (agreement.initiatorId ?? agreement.initiator?.id) == userId,
    AgreementStatus.awaitingFunding =>
      (agreement.recipientId ?? agreement.recipient?.id) == userId,
    _ => false,
  };
}

/// Link security (status, revoke, new link) is answered by the server for the deal's creator only.
bool canManageAgreementLink(Agreement agreement, String? userId) =>
    userId != null && (agreement.initiatorId ?? agreement.initiator?.id) == userId;

/// Whose step it is once the money is held: true for the seller, false for the buyer, null when neither has one.
bool? paidAgreementSellerActs(Agreement agreement) {
  if (agreement.status != AgreementStatus.inProgress &&
      agreement.status != AgreementStatus.funded) return null;
  if (agreement.category == AgreementCategory.physicalGoods) {
    final delivery = agreement.physicalDeliveryContext?.status;
    // Shop orders are created by the server without the app's delivery steps: the seller ships, then the buyer confirms.
    if (delivery == null) return !agreement.shipmentBooked;
    return switch (delivery) {
      PhysicalDeliveryContextStatus.awaitingPackaging ||
      PhysicalDeliveryContextStatus.awaitingDispatch => true,
      PhysicalDeliveryContextStatus.awaitingBuyerAcknowledgement => false,
      _ => null,
    };
  }
  if (!agreement.category.isService) return null;
  if (agreement.disbursementType == DisbursementType.oneTime) return true;
  if (agreement.disbursementType == DisbursementType.milestones) {
    if (agreement.activeMilestoneStatus == 'IN_PROGRESS') return true;
    if (agreement.activeMilestoneStatus == 'READY_FOR_RELEASE') return false;
  }
  return null;
}

/// An accepted seller must be able to view details while the buyer pays.
/// So must a buyer who has accepted a seller's deal but can't pay yet (their address is missing, or the seller is
/// still pricing delivery): the deal page holds those steps, and sending them back to accept made "View deal" a loop.
bool agreementUsesAcceptanceRoute(Agreement agreement, String? userId) =>
    pendingAgreementNeedsAction(agreement, userId) &&
    (agreement.status == AgreementStatus.awaitingRecipient ||
     (agreement.initiatorRole == InitiatorRole.recipient && !deliveryPendingBeforePayment(agreement)));

/// Delivery has to be settled before the buyer pays: they add their address, then the seller picks the price.
bool deliveryPendingBeforePayment(Agreement agreement) =>
    agreement.needsDeliveryAddress || (agreement.hasDeliveryAddress && agreement.deliveryChoice == null);
