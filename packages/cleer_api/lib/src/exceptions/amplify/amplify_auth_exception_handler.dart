import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_core/cleer_core.dart';

class AmplifyAuthExceptionHandler {
  AmplifyAuthExceptionHandler._();

  static AuthFailure handleException(AuthException e) {
    if (e.message.contains('SMS_CONSENT_REQUIRED'))
      return const AuthFailure.unknown(code: 'SMS_CONSENT_REQUIRED');
    if (e.message.contains('SMS_DESTINATION_NOT_READY'))
      return const AuthFailure.unknown(code: 'SMS_DESTINATION_NOT_READY');
    if (e.message.contains('OTP_LIMIT_REACHED'))
      return const AuthFailure.unknown(code: 'OTP_LIMIT_REACHED');
    if (e.message.contains('WHATSAPP_NOT_READY'))
      return const AuthFailure.unknown(code: 'WHATSAPP_NOT_READY');
    // The number already signs in to an account in use, which keeps it (amplify/functions/shared/number-guard.ts).
    if (e.message.contains('NUMBER_OWN_ACCOUNT'))
      return const AuthFailure.unknown(code: 'NUMBER_OWN_ACCOUNT');
    if (e.message.contains('NUMBER_IN_USE'))
      return const AuthFailure.unknown(code: 'NUMBER_IN_USE');
    // Only a SIM-card mobile gets a sign-up or verification code (amplify/functions/shared/phone-line-check.ts).
    if (e.message.contains('NUMBER_NOT_MOBILE'))
      return const AuthFailure.unknown(code: 'NUMBER_NOT_MOBILE');
    if (e.message.contains('NUMBER_INVALID'))
      return const AuthFailure.unknown(code: 'NUMBER_INVALID');
    // The email already signs in to another account (cognito-pre-signup, number-guard.ts).
    if (e.message.contains('EMAIL_ALREADY_REGISTERED'))
      return const AuthFailure.unknown(code: 'EMAIL_ALREADY_REGISTERED');
    // The sign-in service answers "not authorized" for a disabled account and for too many wrong passwords as well
    // as for a wrong password. Telling those people "incorrect password" sends them to reset one that will not work.
    final said = e.message.toLowerCase();
    if (said.contains('disabled')) return const AuthFailure.unknown(code: 'ACCOUNT_DISABLED');
    if (said.contains('attempts exceeded')) return const AuthFailure.unknown(code: 'AUTH_RATE_LIMITED');
    switch (e.runtimeTypeName) {
      case "LimitExceededException":
      case "TooManyRequestsException":
      case "TooManyFailedAttemptsException":
        return const AuthFailure.unknown(code: 'AUTH_RATE_LIMITED');
      case "CodeDeliveryFailureException":
      case "InvalidSmsRoleAccessPolicyException":
      case "InvalidEmailRoleAccessPolicyException":
      case "UnexpectedLambdaException":
        return const AuthFailure.unknown(code: 'AUTH_CODE_DELIVERY_UNAVAILABLE');
      case "InvalidPasswordException":
        return AuthFailure.invalidPasswordException();
      case "InvalidParameterException":
        return AuthFailure.invalidParameterException();
      case "AliasExistsException":
      case "UsernameExistsException":
        return AuthFailure.usernameExistsException();
      case "ExpiredCodeException":
        return AuthFailure.expiredCodeException();
      case "SignedOutException":
        return AuthFailure.signedOutException();
      case "NotAuthorizedServiceException":
        return AuthFailure.notAuthorizedServiceException();
      case "CodeMismatchException":
        return AuthFailure.codeMismatchException();
      case "NetworkException":
        return AuthFailure.networkException();
      case "UserNotFoundException":
        return AuthFailure.userNotFoundException();
      default:
        return AuthFailure.unknown(code: e.runtimeTypeName, message: e.message);
    }
  }

  static AuthFailure handleGenericException(dynamic e) {
    if (e is AuthException) {
      return handleException(e);
    } else {
      return AuthFailure.unknown(message: e.toString());
    }
  }
}
