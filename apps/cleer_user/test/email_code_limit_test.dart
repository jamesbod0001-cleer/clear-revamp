import 'dart:async';

import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/add_email_address/view_model/add_email_address_view_model.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/verify_email_address/view_model/verify_email_address_view_model.dart';
import 'package:cleer/ui/auth/verify_email_address/widgets/verify_email_address_screen.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_core/models/code_delivery_details/code_delivery_details.dart';
import 'package:cleer_core/models/update_user_attribute_result/update_user_attribute_result.dart';
import 'package:flutter/widgets.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _Auth extends AuthUseCase {
  bool limited = false;
  int sends = 0;
  @override
  FutureOr<AuthState> build() => const AuthState.signedOut();
  @override
  Future<ResultDart<CodeDeliveryDetails, AuthFailure>> sendEmailVerificationCode() async {
    sends++;
    return limited
        ? const Failure(AuthFailure.unknown(code: 'AUTH_RATE_LIMITED'))
        : Success(CodeDeliveryDetails(destination: 'j***@example.com', deliveryMedium: 'EMAIL'));
  }

  @override
  Future<ResultDart<UpdateUserAttributeDomainResult, AuthFailure>> updateEmail(String email) async =>
      UpdateUserAttributeDomainResult.confirmationRequired(destination: email, deliveryMedium: 'EMAIL').toSuccess();
}

void main() {
  test('a sign-in service refusal is said in plain words, not as "something went wrong" with a code', () {
    expect(userErrorText(const AuthFailure.unknown(code: 'AUTH_RATE_LIMITED')), 'Too many attempts. Wait a few minutes, then try again.');
    expect(userErrorText(const AuthFailure.codeMismatchException()), isNot(contains('CLR-')));
    expect(userErrorText(const AuthFailure.expiredCodeException()), isNot(contains('CLR-')));
    expect(userErrorText(const AuthFailure.usernameExistsException()), isNot(contains('CLR-')));
    // Something truly unknown still gets the general sentence and a code for support.
    expect(userErrorText(const AuthFailure.unknown(code: 'SomethingNew')), contains('CLR-'));
  });

  test('a code sent less than a minute ago, to the same person, is used again', () {
    final at = DateTime(2026, 12, 11, 10);
    final details = CodeDeliveryDetails(destination: 'j***@example.com', deliveryMedium: 'EMAIL');
    final last = (at: at, owner: 'u1', details: details);
    expect(recentEmailCode(last, 'u1', at.add(const Duration(seconds: 30))), details);
    expect(recentEmailCode(last, 'u1', at.add(CleerRules.emailCodeReuse)), isNull, reason: 'old enough to send a new one');
    expect(recentEmailCode(last, 'u2', at.add(const Duration(seconds: 30))), isNull, reason: 'someone else’s code');
    expect(recentEmailCode(null, 'u1', at), isNull);
  });

  test('opening the code page again straight away does not email a second code', () async {
    final auth = _Auth();
    final box = ProviderContainer(overrides: [authUseCaseProvider.overrideWith(() => auth)]);
    addTearDown(box.dispose);
    final first = box.listen(verifyEmailAddressViewModelProvider, (_, _) {});
    await box.read(verifyEmailAddressViewModelProvider.future);
    expect(auth.sends, 1);
    first.close();
    await box.pump();

    final again = box.listen(verifyEmailAddressViewModelProvider, (_, _) {});
    addTearDown(again.close);
    final form = await box.read(verifyEmailAddressViewModelProvider.future);
    expect(auth.sends, 1);
    expect(form.codeDeliveryDetails.destination, 'j***@example.com');
  });

  test('adding an email already sends a code, so the code page does not send another', () async {
    final auth = _Auth();
    final box = ProviderContainer(overrides: [authUseCaseProvider.overrideWith(() => auth)]);
    addTearDown(box.dispose);
    final add = box.listen(addEmailAddressViewModelProvider, (_, _) {});
    addTearDown(add.close);
    await box.read(addEmailAddressViewModelProvider.notifier).addEmailAddress('ada@example.com');

    final verify = box.listen(verifyEmailAddressViewModelProvider, (_, _) {});
    addTearDown(verify.close);
    final form = await box.read(verifyEmailAddressViewModelProvider.future);
    expect(auth.sends, 0);
    expect(form.codeDeliveryDetails.destination, 'ada@example.com');
  });

  testWidgets('when no more codes can be sent yet, the page still opens for the code already emailed', (tester) async {
    final auth = _Auth()..limited = true;
    await pumpScreen(tester, const VerifyEmailAddressScreen(), overrides: [authUseCaseProvider.overrideWith(() => auth)]);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Something went wrong'), findsNothing);
    expect(find.text('Check your email'), findsOneWidget);
    expect(find.byKey(const Key('tooManyCodes')), findsOneWidget);
    expect(find.textContaining('Enter the newest one from your email'), findsOneWidget);
    expect(find.text('Verify email'), findsOneWidget);
    expect(find.text('Change email'), findsOneWidget);
  });
}
