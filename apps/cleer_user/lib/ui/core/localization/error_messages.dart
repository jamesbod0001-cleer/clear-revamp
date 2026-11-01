import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/material.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';

String getAuthErrorMessage(
  AuthFailure failure,
  BuildContext context, {
  bool inChangePassword = false,
}) {
  final AppLocalizations localizations = AppLocalizations.of(context)!;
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
    UnknownAuthFailure(:final code) =>
      code == 'PASSWORD_ALREADY_SET' ? tr.yourPasswordMayAlreadyBeSet : userErrorText(failure),
  };
}
