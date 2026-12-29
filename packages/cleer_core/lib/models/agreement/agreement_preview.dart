import 'package:cleer_core/models/agreement/agreement_enums.dart';
import 'package:cleer_core/models/milestone/milestone_preview.dart';
import 'package:cleer_core/models/user/user_preview.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'agreement_preview.freezed.dart';

@freezed
abstract class AgreementPreview with _$AgreementPreview {
  const factory AgreementPreview({
    required String shortCode,
    required double amount,
    required String currency,
    required DisbursementType disbursementType,
    required AgreementCategory category,
    DateTime? expectedReleaseDate,
    required String description,
    required InitiatorRole initiatorRole,
    required AgreementStatus status,

    UserPreview? initiator,
    UserPreview? sender,
    UserPreview? recipient,

    String? recipientBankName,
    String? recipientAccountName,
    String? recipientAccountNumber,

    List<MilestonePreview>? milestones,

    /// What a not-yet-verified visitor may see: a price band, the masked invited number and the sender's record.
    String? amountRange,
    String? lockedToMasked,
    @Default(false) bool isInvitee,
    int? initiatorTrust,
    int? initiatorCompleted,
    /// Average stars others gave the sender, shown from 3 ratings on (null below that).
    double? initiatorRating,
    int? initiatorRatings,
    /// The person who made the deal has proved their identity. False on older servers.
    @Default(false) bool initiatorVerified,
    /// The invited seller's own price proposal, waiting for the buyer's answer.
    double? proposedAmount,
    @Default(false) bool proposedByMe,
    /// The buyer agreed to a new price the seller proposed; the seller accepts next.
    @Default(false) bool priceAgreed,
    @Default(false) bool fundsSecured,
    /// Who carries the payment fee and any courier fee included in [amount]. Null on older servers.
    String? feeBearer,
    @Default(false) bool feeWaived,
    double? deliveryFee,
    /// Who arranges delivery ('SELF' = the seller's own rider). Only on the full view; null on older servers.
    String? deliveryChoice,
    /// The seller offers courier delivery, so the invited buyer can see a price before accepting.
    @Default(false) bool courierAvailable,
    /// Weight of the parcel the buyer's courier price was worked out for.
    double? deliveryParcelKg,
    /// Where the buyer wants it, as the seller may see it (a state, or city and country). Never the street or phone.
    String? deliveryArea,
    /// The buyer gave a delivery address, so the seller chooses delivery (a courier price, or by themselves) to accept.
    @Default(false) bool deliveryAddressGiven,
    String? goodsDestination,
    /// The IMEI or VIN the seller recorded on the deal (IMEI | VIN), shown to the invited buyer before paying.
    String? itemIdKind,
    String? itemIdValue,
    String? itemIdValue2,
  }) = _AgreementPreview;
}
