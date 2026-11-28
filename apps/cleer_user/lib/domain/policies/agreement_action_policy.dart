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

/// An accepted seller must be able to view details while the buyer pays.
bool agreementUsesAcceptanceRoute(Agreement agreement, String? userId) =>
    pendingAgreementNeedsAction(agreement, userId) &&
    (agreement.status == AgreementStatus.awaitingRecipient ||
     agreement.initiatorRole == InitiatorRole.recipient);
