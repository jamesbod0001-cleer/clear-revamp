import 'dart:async';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/verify_email_address/view_model/verify_email_address_view_model.dart';
import 'package:cleer/ui/auth/verify_email_address/widgets/verify_email_address_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/code_delivery_details/code_delivery_details.dart';
import 'package:cleer_core/models/confirm_user_attribute_result/confirm_user_attribute_result.dart';
import 'package:cleer_core/models/update_user_attribute_result/update_user_attribute_result.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';
import 'screenshots/harness.dart';

class EmailAuth extends AuthUseCase {
  bool rejectCode = false, rejectSend = false;
  int sends = 0, confirms = 0;
  Completer<void>? pending;
  @override
  FutureOr<AuthState> build() => const AuthState.signedOut();
  @override
  Future<ResultDart<CodeDeliveryDetails, AuthFailure>>
  sendEmailVerificationCode() async {
    sends++;
    if (pending != null) await pending!.future;
    return rejectSend
        ? const Failure(AuthFailure.networkException())
        : Success(
            CodeDeliveryDetails(
              destination: 'j***@example.com',
              deliveryMedium: 'EMAIL',
            ),
          );
  }

  @override
  Future<ResultDart<ConfirmUserAttributeDomainResult, AuthFailure>>
  confirmEmailVerificationCode(String code) async {
    confirms++;
    if (pending != null) await pending!.future;
    return rejectCode
        ? const Failure(AuthFailure.codeMismatchException())
        : const Success(ConfirmUserAttributeDomainResult.success());
  }

  @override
  Future<ResultDart<UpdateUserAttributeDomainResult, AuthFailure>> updateEmail(
    String email,
  ) async => UpdateUserAttributeDomainResult.confirmationRequired(
    destination: email,
    deliveryMedium: 'EMAIL',
  ).toSuccess();
}

void main() {
  test(
    'successful email verification retains delivery state while awaiting the server',
    () async {
      final auth = EmailAuth();
      final c = ProviderContainer(
        overrides: [authUseCaseProvider.overrideWith(() => auth)],
      );
      addTearDown(c.dispose);
      final sub = c.listen(verifyEmailAddressViewModelProvider, (_, __) {});
      addTearDown(sub.close);
      await c.read(verifyEmailAddressViewModelProvider.future);
      final vm = c.read(verifyEmailAddressViewModelProvider.notifier);
      auth.pending = Completer<void>();
      final first = vm.verifyEmailAddress('123456');
      await vm.verifyEmailAddress('123456');
      expect(auth.confirms, 1);
      auth.pending!.complete();
      await first;
      expect(c.read(verifyEmailAddressViewModelProvider).hasError, false);
      expect(vm.formState?.codeDeliveryDetails.destination, 'j***@example.com');
      expect(
        c
            .read(verifyEmailAddressViewModelProvider)
            .value
            ?.confirmUserAttributeDomainResult,
        isA<ConfirmUserAttributeSuccess>(),
      );
    },
  );
  test(
    'wrong code and resend failure preserve the address and allow retry',
    () async {
      final auth = EmailAuth();
      final c = ProviderContainer(
        overrides: [authUseCaseProvider.overrideWith(() => auth)],
      );
      addTearDown(c.dispose);
      final sub = c.listen(verifyEmailAddressViewModelProvider, (_, __) {});
      addTearDown(sub.close);
      await c.read(verifyEmailAddressViewModelProvider.future);
      final vm = c.read(verifyEmailAddressViewModelProvider.notifier);
      auth.rejectCode = true;
      await vm.verifyEmailAddress('123456');
      expect(c.read(verifyEmailAddressViewModelProvider).hasError, true);
      expect(vm.formState?.codeDeliveryDetails.destination, 'j***@example.com');
      auth.rejectSend = true;
      await vm.resendCode();
      expect(vm.formState?.codeDeliveryDetails.destination, 'j***@example.com');
      auth.rejectSend = false;
      await vm.resendCode();
      expect(c.read(verifyEmailAddressViewModelProvider).hasError, false);
      await vm.changeEmail('new@example.com');
      expect(
        c
            .read(verifyEmailAddressViewModelProvider)
            .value
            ?.codeDeliveryDetails
            .destination,
        'new@example.com',
      );
    },
  );
  test(
    'leaving the email screen during a request does not dispose its pending operation',
    () async {
      final auth = EmailAuth();
      final c = ProviderContainer(
        overrides: [authUseCaseProvider.overrideWith(() => auth)],
      );
      addTearDown(c.dispose);
      final sub = c.listen(verifyEmailAddressViewModelProvider, (_, _) {});
      await c.read(verifyEmailAddressViewModelProvider.future);
      auth.pending = Completer<void>();
      final op = c
          .read(verifyEmailAddressViewModelProvider.notifier)
          .verifyEmailAddress('123456');
      sub.close();
      await c.pump();
      auth.pending!.complete();
      await op;
      await c.pump();
    },
  );
  testWidgets(
    'initial email-code delivery failure shows retry instead of a null-state crash',
    (tester) async {
      final auth = EmailAuth()..rejectSend = true;
      await pumpScreen(
        tester,
        const VerifyEmailAddressScreen(),
        overrides: [authUseCaseProvider.overrideWith(() => auth)],
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Try again'), findsOneWidget);
    },
  );
}
