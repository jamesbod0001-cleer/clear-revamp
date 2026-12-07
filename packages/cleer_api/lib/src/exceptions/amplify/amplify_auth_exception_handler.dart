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
