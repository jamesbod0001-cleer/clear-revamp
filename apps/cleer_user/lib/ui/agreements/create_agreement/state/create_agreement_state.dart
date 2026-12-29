import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/models/agreement/agreement.dart';
import 'package:cleer_core/models/agreement/agreement_enums.dart';
import 'package:cleer_core/models/bank/bank.dart';
import 'package:cleer_core/models/payout_destination/payout_destination.dart';
import 'package:cleer_core/models/recipient_resolution/recipient_resolution.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:cleer/ui/agreements/item_identity/item_identity.dart';

part 'create_agreement_state.freezed.dart';

enum CreateAgreementStep {
  setup, // Maps to AgreementSetupStep
  additionalDetails, // Maps to AdditionalDetailsStep
  review, // Maps to AgreementReviewStep
  payment,
  fundsSecured,
  agreementCreated, // For request payment type
}

enum GoodsDestination {
  deliveredInNigeria,
  familyOrFriendInNigeria,
  shippedAbroad,
}

enum ServiceLocation {
  remotely,
  onSiteInNigeria,
}

@freezed
abstract class CreateAgreementState with _$CreateAgreementState {
  const factory CreateAgreementState({
    @Default(AgreementType.send) AgreementType type,
    @Default(CreateAgreementStep.setup) CreateAgreementStep currentStep,
    required CreateAgreementFormData formData,
    Agreement? agreement,
    @Default(false) bool buyerAbroad,
  }) = _CreateAgreementState;
}

@freezed
abstract class CreateAgreementFormData with _$CreateAgreementFormData {
  const factory CreateAgreementFormData({
    required InitiatorRole initiatorRole,
    @Default('') String amount,

    // For when initiator is sender
    Bank? recipientBank,
    @Default('') String recipientAccountNumber,
    RecipientResolution? recipientResolution,

    // For when initiator is recipient
    PayoutDestination? payoutDestination,

    DisbursementType? disbursementType,
    List<MilestoneDraft>? milestones,
    AgreementCategory? category,
    DateTime? releaseDate,
    @Default('') String description,
    @Default(false) bool isPerishable,
    @Default('SENDER') String feeBearer,
    @Default('') String invitedPhone,
    /// Pay again: the finished deal this one repeats, and the seller's name and initials to show. The app never has
    /// that seller's number; the server sends the deal to it (functions/shared/pay-again.ts).
    @Default('') String repeatOf,
    @Default('') String repeatName,
    @Default('') String repeatInitials,
    @Default(false) bool payToBank,
    GoodsDestination? goodsDestination,
    ServiceLocation? serviceLocation,
    TrustedPersonDraft? trustedPerson,
    /// The buyer's delivery address, in the shape the server takes. Only used to price delivery: the seller never sees it.
    Map<String, dynamic>? dropoff,
    /// The most the buyer will pay for delivery (optional). The seller can't choose a dearer courier.
    double? maxDeliveryFee,
    /// A seller's deal for a phone or car: the IMEI (and a dual-SIM phone's second one) or VIN, optional. Saved on the
    /// deal right after it is made (item_identity.dart); the buyer sees it before paying.
    @Default('') String itemIdentity,
    @Default('') String itemIdentity2,
  }) = _CreateAgreementFormData;

  factory CreateAgreementFormData.empty(AgreementType type) =>
      CreateAgreementFormData(initiatorRole: type.initiatorRole);
}

/// A one-time deal needs its release date; a staged deal needs the stages entered on step 1.
bool releasePlanComplete(CreateAgreementFormData form) => switch (form.disbursementType) {
      DisbursementType.milestones => form.milestones?.isNotEmpty ?? false,
      DisbursementType.oneTime => form.releaseDate != null,
      _ => true,
    };

/// A staged deal whose stages have not been entered yet: the stage editor must open before review.
bool stagesStillNeeded(CreateAgreementFormData form) => form.disbursementType == DisbursementType.milestones && !releasePlanComplete(form);

/// True once the digits typed can no longer become a Nigerian mobile: the number after a leading 0 or 234 does not
/// start with 7, 8 or 9, or runs past ten digits. A number still being typed, "2" and "23" included, is not wrong yet.
bool nigerianMobileTypedWrong(String input) {
  final typed = input.replaceAll(RegExp(r'\D'), '');
  if ('234'.startsWith(typed)) return false;
  final local = typed.startsWith('234') ? typed.substring(3) : typed.startsWith('0') ? typed.substring(1) : typed;
  if (local.isEmpty) return false;
  return !RegExp(r'^[789]').hasMatch(local) || local.length > 10;
}

/// The full number a typed lock number stands for, or null when it cannot be one. A Nigerian number may be typed
/// with 0, 234 or +234 and any spacing; a number from another country needs its + code.
String? lockPhoneE164(String input) {
  final typed = input.trim();
  if (typed.isEmpty) return null;
  final digits = typed.replaceAll(RegExp(r'\D'), '');
  if (typed.startsWith('+') && !digits.startsWith('234')) {
    return digits.length >= 10 && digits.length <= 15 ? '+$digits' : null;
  }
  final local = nigerianLocalDigits(typed);
  return RegExp(r'^[789]\d{9}$').hasMatch(local) ? '+234$local' : null;
}

/// The digits after +234. A typed leading 0 or 234 is dropped, so "0802 345 6789" and "2348023456789" both give "8023456789".
String nigerianLocalDigits(String input) {
  var d = input.replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('234') && d.length > 10) d = d.substring(3);
  if (d.startsWith('0')) d = d.substring(1);
  return d;
}

/// Ten digits starting 7, 8 or 9: a Nigerian mobile as written after +234.
bool isNigerianMobileLocal(String localDigits) => RegExp(r'^[789]\d{9}$').hasMatch(localDigits);

/// The relationship chip's text for a stored code.
String relationshipLabel(String code) => switch (code) {
      'PARENT' => tr.parent,
      'SIBLING' => tr.sibling,
      'FRIEND' => tr.friend,
      _ => tr.issueReasonOther,
    };

@freezed
abstract class TrustedPersonDraft with _$TrustedPersonDraft {
  const factory TrustedPersonDraft({
    @Default('') String name,
    @Default('') String phone,
    @Default('OTHER') String relationship,
  }) = _TrustedPersonDraft;
}

@freezed
abstract class MilestoneDraft with _$MilestoneDraft {
  const factory MilestoneDraft({
    required String id,
    @Default('') String name,
    @Default(0.0) double amount,
    DateTime? releaseDate,
  }) = _MilestoneDraft;
}

/// The IMEI or VIN box for this form: a seller's deal for a phone, tablet or car. Null: no box.
ItemIdentityKind? formItemIdentityKind(CreateAgreementFormData form) => form.initiatorRole == InitiatorRole.recipient
    ? itemIdentityKindFor(category: form.category, description: form.description)
    : null;

/// The box is optional, but a number typed wrong holds the form until it is fixed or cleared.
bool formItemIdentityOk(CreateAgreementFormData form) {
  final kind = formItemIdentityKind(form);
  if (kind == null) return true;
  return itemIdentityError(kind, form.itemIdentity) == null &&
      (kind != ItemIdentityKind.imei || itemIdentityError(kind, form.itemIdentity2) == null);
}
