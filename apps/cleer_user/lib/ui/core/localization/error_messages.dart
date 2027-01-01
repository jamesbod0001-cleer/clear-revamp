import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/material.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';

String getAuthErrorMessage(
  AuthFailure failure,
  BuildContext context, {
  bool inChangePassword = false,
  bool requestingRecoveryCode = false,
}) {
  final AppLocalizations localizations = AppLocalizations.of(context)!;
  if (requestingRecoveryCode &&
      (failure is InvalidParameterException ||
          failure is UserNotFoundException ||
          failure is NotAuthorizedServiceException)) {
    return localizations.recoveryCodeUnavailable;
  }
  return switch (failure) {
    InvalidPasswordException() => localizations.invalidPasswordExceptionMessage,
    InvalidParameterException() =>
      localizations.invalidParameterExceptionMessage,
    UsernameExistsException() => localizations.usernameExistsExceptionMessage,
    CodeMismatchException() => localizations.codeMismatchExceptionMessage,
    ExpiredCodeException() => localizations.expiredCodeExceptionMessage,
    SignedOutException() => localizations.signedOutExceptionMessage,
    NotAuthorizedServiceException() =>
      inChangePassword
          ? localizations
                .yourOldPasswordIsIncorrectOrYouAreNotAuthorizedToChangePassword
          : localizations.notAuthorizedServiceExceptionMessage,
    NetworkException() => localizations.networkExceptionMessage,
    UserNotFoundException() => localizations.userNotFoundExceptionMessage,
    UnknownAuthFailure(:final code) => switch (code) {
      'AUTH_RATE_LIMITED' => localizations.authTryAgainLater,
      'ACCOUNT_DISABLED' => localizations.authAccountDisabled,
      'AUTH_CODE_DELIVERY_UNAVAILABLE' =>
        requestingRecoveryCode
            ? localizations.recoveryCodeUnavailable
            : localizations.authCodeDeliveryUnavailable,
      'OTP_LIMIT_REACHED' => tr.authOtpLimitReached,
      'NUMBER_OWN_ACCOUNT' => tr.authNumberOwnAccount,
      'NUMBER_IN_USE' => tr.authNumberInUse,
      'NUMBER_NOT_MOBILE' => tr.authNumberNotMobile,
      'NUMBER_INVALID' => tr.authNumberInvalid,
      'WHATSAPP_NOT_READY' => tr.authWhatsappCodeUnavailable,
      'PASSWORD_ALREADY_SET' => tr.yourPasswordMayAlreadyBeSet,
      'SIGNUP_SESSION_EXPIRED' => tr.signupSessionExpired,
      'SIGNUP_SESSION_ERROR' => tr.signupSessionRecovery,
      'SMS_DESTINATION_NOT_READY' => tr.signupUsSmsPending,
      'SIGNUP_EMAIL_UNAVAILABLE' => tr.signupEmailUnavailable,
      'SIGNUP_RATE_LIMITED' => tr.signupEmailRateLimit,
      'SIGNUP_REQUEST_IN_PROGRESS' => tr.signupCodeInProgress,
      'SIGNUP_ATTEMPTS_EXCEEDED' => tr.signupCodeAttemptsExceeded,
      'SIGNUP_RESEND_COOLDOWN' => tr.signupCodeCooldown,
      'SIGNUP_CONTACT_CHANGED' => tr.signupContactChanged,
      'EMAIL_ALREADY_REGISTERED' => tr.signupContactRegistered,
      'SIGNUP_EMAIL_THROWAWAY' => tr.signupEmailThrowaway,
      'SMS_CONSENT_REQUIRED' =>
        'Please request a new code and confirm SMS consent before sending.',
      _ => userErrorText(failure),
    },
  };
}
