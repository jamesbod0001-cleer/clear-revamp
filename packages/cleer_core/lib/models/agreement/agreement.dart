import 'package:cleer_core/cleer_core.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'agreement.freezed.dart';

/// Bank placeholder on agreements sent to a phone number; the seller sets the real one when accepting.
const kPendingPayout = 'PENDING';

@freezed
abstract class Agreement with _$Agreement {
  const Agreement._();

  const factory Agreement({
    required String? id,
    required String shortCode,
    required double amount,
    required String currency,
    required DisbursementType disbursementType,
    required AgreementCategory category,
    DateTime? expectedReleaseDate,
    required String description,
    required InitiatorRole initiatorRole,
    @Default(AgreementStatus.draft) AgreementStatus status,
    PhysicalDeliveryContext? physicalDeliveryContext,
    List<String>? participants,
    String? lastUpdatedBy,
    String? activeMilestoneId,
    String? activeMilestoneStatus,
    String? activeMilestoneName,
    double? activeMilestoneAmount,
    DateTime? activeMilestoneExpectedReleaseDate,
    DateTime? releaseEligibleAt,
    PayoutDestination? payoutDestination,
    String? senderId,
    String? recipientId,
    String? initiatorId,
    String? senderName,
    String? recipientName,
    String? initiatorName,
    @Default(false) bool chatAccepted,
    @Default(false) bool canSendChat,
    User? initiator,
    User? sender,
    User? recipient,
    DateTime? createdAt,
  }) = _Agreement;

  String get shareLink => '${AppConfig.appBaseUrl}/a/$shortCode';
}
