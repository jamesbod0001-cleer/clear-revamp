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
    String? goodsDestination,
    String? serviceLocation,
    String? trustedPersonDraft,
    String? senderId,
    String? recipientId,
    String? initiatorId,
    String? senderName,
    String? recipientName,
    String? initiatorName,
    @Default(false) bool chatAccepted,
    @Default(false) bool canSendChat,
    /// Who carries the payment fee: SENDER (buyer), SPLIT or RECIPIENT (seller). Server value.
    @Default('SENDER') String feeBearer,
    @Default(false) bool feeWaived,
    /// Courier fee the buyer pays with the item. When set, [amount] already includes it.
    double? deliveryFee,
    /// Bought from a shop listing, so courier delivery can be priced and added before paying.
    @Default(false) bool shopOrder,
    /// The buyer can see a courier price and add it before paying.
    @Default(false) bool courierAvailable,
    /// Courier delivery is on this deal and the buyer may still take it out (not after the seller accepted it).
    @Default(false) bool courierRemovable,
    /// The viewer is the seller and may say where a courier collects from; and whether they already have.
    @Default(false) bool canOfferCourier,
    @Default(false) bool courierOffered,
    /// A delivery is booked for this order, so the next step is the buyer's.
    @Default(false) bool shipmentBooked,
    /// Set for the seller when the buyer's courier price was worked out for a parcel weight they still need to confirm.
    double? parcelToConfirmKg,
    /// How the seller gets it to the buyer, chosen before payment: 'COURIER' (a price on the deal) or 'SELF'.
    String? deliveryChoice,
    /// Where it is going, as the seller may see it: a state ("Lagos") or "City, Country". Never the street or phone.
    String? deliveryArea,
    /// The buyer gave a delivery address (only the buyer can read it).
    @Default(false) bool hasDeliveryAddress,
    /// The viewer is the buyer and must add where it should be delivered before the seller can price it.
    @Default(false) bool needsDeliveryAddress,
    /// The buyer's address is in and the seller still has to choose delivery.
    @Default(false) bool sellerMustChooseDelivery,
    /// The seller's payout is held: the account isn't in their verified name. They can pick another account.
    @Default(false) bool payoutNameHold,
    /// The seller's payout is held because the deal's payout account was removed. They can pick another account.
    @Default(false) bool payoutAccountMissing,
    /// Where the money will be paid, as both sides may see it: the bank, the name on the account and its last four
    /// digits (server: agreementContext). Null while the seller has not added a bank. Only the seller can read
    /// [payoutDestination] itself, so the buyer's screens use these.
    String? payeeBankName,
    String? payeeAccountName,
    String? payeeLast4,
    /// What was chosen, for the buyer's review: kind, courier, service, etaHours, enteredBySeller, fee. No addresses.
    Map<String, dynamic>? deliveryChoiceSummary,
    /// A seller's deposit order or job in stages: the dated terms both sides agreed (config/order_terms.dart).
    Map<String, dynamic>? orderTerms,
    User? initiator,
    User? sender,
    User? recipient,
    DateTime? createdAt,
  }) = _Agreement;

  /// Item, delivery and payment fee for this deal, the same figures on every screen.
  PaymentBreakdown get breakdown =>
      PaymentBreakdown.ofTotal(total: amount, deliveryFee: deliveryFee, feeBearer: feeBearer, feeWaived: feeWaived);

  /// A parcel going abroad (import duty is the receiver's, longer delivery and check times).
  bool get shippedAbroad => goodsDestination == 'shippedAbroad';

  String get shareLink => '${AppConfig.appBaseUrl}/a/$shortCode';
}
