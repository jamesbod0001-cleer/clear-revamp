import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/models/v5/v5_models.dart';

/// The words for identity checks and account tiers, in the person's language. cleer_core keeps only the codes and
/// numbers (TierSpec, IdentityResult.reason); the text lives here so it follows the app's language.

String tierTitle(KycTier t) => switch (t) {
      KycTier.phone => tr.kycTierPhoneTitle,
      KycTier.nin => tr.kycTierNinTitle,
      KycTier.business => tr.kycTierBusinessTitle,
    };

String tierRequirement(KycTier t) => switch (t) {
      KycTier.phone => tr.kycTierPhoneRequirement,
      KycTier.nin => tr.kycTierNinRequirement,
      KycTier.business => tr.kycTierBusinessRequirement,
    };

/// Why an identity check didn't pass, from the server's reason code.
String identityReasonText(String? reason) => switch (reason) {
      'UNDERAGE' => tr.idReasonUnderage,
      'DOB_UNVERIFIED' => tr.idReasonDobUnverified,
      'IDENTITY_LINK_REQUIRED' => tr.idReasonLinkRequired,
      'IDENTITY_IN_USE' || 'BVN_IN_USE' => tr.idReasonIdentityInUse,
      'NIN_NOT_FOUND' => tr.idReasonNinNotFound,
      'NAME_MISMATCH' => tr.idReasonNameMismatch,
      'FACE_MISMATCH' => tr.idReasonFaceMismatch,
      'LIVENESS_FAILED' => tr.idReasonLivenessFailed,
      'NIN_IN_USE' => tr.idReasonNinInUse,
      'ALREADY_IN_REVIEW' => tr.idReasonAlreadyInReview,
      _ => tr.idReasonOther,
    };
