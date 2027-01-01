import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/src/exceptions/amplify/amplify_api_exception_handler.dart';
import 'package:cleer_api/src/exceptions/amplify/amplify_auth_exception_handler.dart';
import 'package:cleer_api/src/exceptions/backend_exception.dart';
import 'package:cleer_api/src/mappers/amplify_auth_mappers.dart';
import 'package:amplify_auth_cognito/amplify_auth_cognito.dart' show CognitoSignInResult;
import 'package:cleer_api/src/services/api/mixins/api_error_checker.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  unsupportedSignInStepTests();
  directModelRefusalTests();
  test('the code send limit and WhatsApp outage are recognised from the sender message', () {
    final limit = AmplifyAuthExceptionHandler.handleException(
      const UnknownException('CustomSMSSender failed with error OTP_LIMIT_REACHED: Too many codes requested. Try again later.'),
    );
    expect((limit as UnknownAuthFailure).code, 'OTP_LIMIT_REACHED');
    final whatsapp = AmplifyAuthExceptionHandler.handleException(
      const UnknownException('CustomSMSSender failed with error WHATSAPP_NOT_READY.'),
    );
    expect((whatsapp as UnknownAuthFailure).code, 'WHATSAPP_NOT_READY');
    final registered = AmplifyAuthExceptionHandler.handleException(
      const UnknownException('PreSignUp failed with error EMAIL_ALREADY_REGISTERED: An account already uses these contact details.'),
    );
    expect((registered as UnknownAuthFailure).code, 'EMAIL_ALREADY_REGISTERED');
  });

  test('a number that is not a SIM-card mobile is recognised at sign-up and when a code is sent', () {
    String code(String message) =>
        (AmplifyAuthExceptionHandler.handleException(UnknownException(message)) as UnknownAuthFailure).code!;
    expect(code('PreSignUp failed with error NUMBER_NOT_MOBILE: Use a mobile number on a SIM card.'), 'NUMBER_NOT_MOBILE');
    expect(code('CustomSMSSender failed with error NUMBER_NOT_MOBILE: Use a mobile number on a SIM card.'), 'NUMBER_NOT_MOBILE');
    expect(code('PreSignUp failed with error NUMBER_INVALID: This isn’t a valid phone number.'), 'NUMBER_INVALID');
  });

  test('a provider refusal sent as code|message becomes its typed failure', () {
    DataFailure from(String raw) => AmplifyApiExceptionHandler.handleException(BackendException.fromServer(raw));
    expect(from('1140400|Charge not successful'), const DataFailure.paymentDeclined());
    expect(from('1121400|Invalid authorization'), const DataFailure.verificationFailed());
    expect(from('1130400|Amount below minimum'), const DataFailure.transactionLimitExceeded());
    final refusal = from('LIMIT_EXCEEDED|This is above your account limit.') as UnknownDataFailure;
    expect(refusal.code, 'LIMIT_EXCEEDED');
    expect(refusal.message, 'This is above your account limit.');
  });
}

class _Checker with ApiErrorChecker {}

GraphQLResponse<String> _refused(String message) => GraphQLResponse<String>(
  data: null,
  errors: [GraphQLResponseError(message: message, errorType: 'Unauthorized')],
);

void directModelRefusalTests() {
  test('a server rule refusal on a direct model call keeps its code', () {
    DataFailure failure(String message) {
      try {
        _Checker().validateResponse(_refused(message));
      } on BackendException catch (e) {
        return AmplifyApiExceptionHandler.handleException(e);
      }
      throw StateError('not refused');
    }

    expect((failure('LOCKED_FIELD_firstName') as UnknownDataFailure).code, 'LOCKED_FIELD_firstName');
    expect((failure('UPDATE_REQUIRED') as UnknownDataFailure).code, 'UPDATE_REQUIRED');
    final plain = failure('Not Authorized to access updateUser on type Mutation') as UnknownDataFailure;
    expect(plain.code, 'BackendException');
    expect(plain.message, contains('Not Authorized'));
  });
}

void unsupportedSignInStepTests() {
  test('a sign-in step the app has no screen for fails as an auth error, not a crash', () {
    const result = CognitoSignInResult(
      isSignedIn: false,
      nextStep: AuthNextSignInStep(signInStep: AuthSignInStep.confirmSignInWithOtp),
    );
    expect(() => result.toDomain(), throwsA(isA<AuthException>()));
  });
}
