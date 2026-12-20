import 'package:cleer/ui/auth/login/widgets/login_screen.dart';
import 'package:cleer/ui/auth/forgot_password/widgets/forgot_password_screen.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:flutter/material.dart';
import 'screenshots/harness.dart';
import 'dart:async';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/login/view_model/login_view_model.dart';
import 'package:cleer/ui/auth/login/state/login_state.dart';
import 'package:cleer/ui/auth/forgot_password/view_model/forgot_password_view_model.dart';
import 'package:cleer/ui/auth/forgot_password/state/forgot_password_state.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/sign_in_result/sign_in_result.dart';
import 'package:cleer_core/models/reset_password_result/reset_password_result.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';

class _Auth extends AuthUseCase {
  final logins = <SignInParams>[];
  final resets = <String>[];
  final confirms = <ConfirmResetPasswordParams>[];
  bool reject = true;
  AuthFailure? recoveryFailure;
  Completer<void>? recoveryPending;
  Completer<void>? pending;
  @override
  FutureOr<AuthState> build() => const AuthState.signedOut();
  @override
  Future<ResultDart<SignInDomainResult, AuthFailure>> signIn(
    SignInParams params,
  ) async {
    logins.add(params);
    if (pending != null) await pending!.future;
    return reject
        ? const Failure(AuthFailure.notAuthorizedServiceException())
        : const Success(SignInDomainResult.success());
  }

  @override
  Future<ResultDart<ResetPasswordDomainResult, AuthFailure>> resetPassword(
    String identifier,
  ) async {
    resets.add(identifier);
    await recoveryPending?.future;
    if (recoveryFailure case final failure?) return Failure(failure);
    return const Success(
      ResetPasswordDomainResult.confirmationRequired(
        destination: 'email',
        deliveryMedium: 'EMAIL',
      ),
    );
  }

  @override
  Future<ResultDart<ResetPasswordDomainResult, AuthFailure>>
  confirmResetPassword(ConfirmResetPasswordParams params) async {
    confirms.add(params);
    return const Success(ResetPasswordDomainResult.success());
  }
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets(
    'email recovery stays visible, survives switching apps and times out',
    (tester) async {
      final auth = _Auth()..recoveryPending = Completer<void>();
      await pumpScreen(
        tester,
        const ForgotPasswordScreen(),
        size: const Size(390, 1000),
        overrides: [
          authUseCaseProvider.overrideWith(() => auth),
          connectionStatusProvider.overrideWith(
            (ref) => Stream.value(AppConnectionStatus.connected),
          ),
        ],
      );
      await tester.pumpAndSettle();
      // One line covers both ways in, and there is a way back to log in.
      expect(
        find.text('Enter the phone number or email you confirmed when you signed up. We’ll send a 6-digit code to reset it.'),
        findsOneWidget,
      );
      expect(find.text('Send code'), findsOneWidget);
      expect(find.text('Back to log in'), findsOneWidget);
      // What a reset changes, said before the code is sent.
      expect(
        find.text(
          'For your safety, money you release in the 24 hours after a password reset is sent once that time has passed. Money in your deals stays held, and payouts to your bank are not paused.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Use Email Instead'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'buyer@example.com');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send code'));
      await tester.pump();
      expect(find.text('Requesting code…'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      for (final appState in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(appState);
      }
      await tester.pump(const Duration(seconds: 21));
      await tester.pumpAndSettle();
      expect(find.text('buyer@example.com'), findsOneWidget);
      expect(find.text('I already have a code'), findsOneWidget);
      await tester.tap(find.text('I already have a code'));
      await tester.pumpAndSettle();
      expect(find.text('Resend code'), findsOneWidget);
      auth.recoveryPending!.complete();
      await tester.pumpAndSettle();
    },
  );

  test('opening recovery again restores only an unexpired identifier', () async {
    FlutterSecureStorage.setMockInitialValues({
      'password_recovery_draft':
          '{"identifier":"+2348012345678","expires":"${DateTime.now().add(const Duration(minutes: 5)).toIso8601String()}"}',
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final restored = await container.read(
      forgotPasswordViewModelProvider.future,
    );
    expect(restored.forgotPasswordStep, ForgotPasswordStep.resetPassword);
    expect(restored.forgotPasswordFormData.phoneNumber, '+2348012345678');
    expect(restored.forgotPasswordFormData.code, isEmpty);
    expect(restored.forgotPasswordFormData.newPassword, isEmpty);
  });

  testWidgets(
    'Nigerian phone recovery normalizes the number and shows actionable errors',
    (tester) async {
      final auth = _Auth()
        ..recoveryFailure = const AuthFailure.invalidParameterException();
      await pumpScreen(
        tester,
        const ForgotPasswordScreen(),
        size: const Size(390, 1000),
        overrides: [authUseCaseProvider.overrideWith(() => auth)],
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '8012345678');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send code'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      // The consent step's own button carries the same words as the one behind it.
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Send code'),
        ),
      );
      await tester.pumpAndSettle();

      expect(auth.resets.single, '+2348012345678');
      expect(
        find.textContaining('We couldn’t send a recovery code'),
        findsOneWidget,
      );
      expect(find.text('8012345678'), findsOneWidget);
      expect(find.text('Use Email Instead'), findsOneWidget);
      expect(find.textContaining('parameters are invalid'), findsNothing);
    },
  );

  testWidgets(
    'wrong password keeps the international country and entered number on screen',
    (tester) async {
      final auth = _Auth();
      await pumpScreen(
        tester,
        const LoginScreen(),
        size: const Size(390, 1000),
        overrides: [
          authUseCaseProvider.overrideWith(() => auth),
          connectionStatusProvider.overrideWith(
            (ref) => Stream.value(AppConnectionStatus.connected),
          ),
          biometricEnabledProvider.overrideWith((ref) async => false),
        ],
      );
      await tester.tap(find.text('NG +234'));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'United States');
      await settle(tester);
      await tester.tap(find.text('United States').last);
      await settle(tester);
      await tester.enterText(find.byType(TextField).first, '4695550123');
      await tester.enterText(find.byType(TextField).last, 'incorrect-password');
      await settle(tester);
      await tester.ensureVisible(find.text('Log in'));
      await tester.tap(find.text('Log in'));
      await settle(tester);
      expect(auth.logins.single.identifier, '+14695550123');
      expect(find.text('US +1'), findsOneWidget);
      expect(find.text('4695550123'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  test(
    'failed international login retains its form and can retry without double submission',
    () async {
      final auth = _Auth();
      final c = ProviderContainer(
        overrides: [authUseCaseProvider.overrideWith(() => auth)],
      );
      addTearDown(c.dispose);
      final sub = c.listen(loginViewModelProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(loginViewModelProvider.future);
      final vm = c.read(loginViewModelProvider.notifier);
      vm.onFormChanged(
        const LoginFormData(
          phoneNumber: '+14695550123',
          password: 'example-password',
        ),
      );
      auth.pending = Completer<void>();
      final request = vm.login();
      await vm.login();
      expect(auth.logins.length, 1);
      auth.pending!.complete();
      await request;
      expect(c.read(loginViewModelProvider).hasError, isTrue);
      expect(vm.formState.loginFormData.phoneNumber, '+14695550123');
      auth.reject = false;
      vm.onFormChanged(
        vm.formState.loginFormData.copyWith(password: 'corrected-password'),
      );
      await vm.login();
      expect(auth.logins.last.identifier, '+14695550123');
      expect(auth.logins.last.password, 'corrected-password');
      expect(
        c.read(loginViewModelProvider).value!.signInDomainResult,
        const SignInDomainResult.success(),
      );
    },
  );
  test(
    'email login passes the email rather than a Nigerian phone alias',
    () async {
      final auth = _Auth()..reject = false;
      final c = ProviderContainer(
        overrides: [authUseCaseProvider.overrideWith(() => auth)],
      );
      addTearDown(c.dispose);
      final sub = c.listen(loginViewModelProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(loginViewModelProvider.future);
      final vm = c.read(loginViewModelProvider.notifier)..toggleLoginMode();
      vm.onFormChanged(
        const LoginFormData(
          email: 'you@example.com',
          password: 'example-password',
        ),
      );
      await vm.login();
      expect(auth.logins.single.identifier, 'you@example.com');
    },
  );
  test(
    'international password recovery keeps identifier, code and new password across loading',
    () async {
      final auth = _Auth();
      final c = ProviderContainer(
        overrides: [authUseCaseProvider.overrideWith(() => auth)],
      );
      addTearDown(c.dispose);
      final sub = c.listen(forgotPasswordViewModelProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(forgotPasswordViewModelProvider.future);
      final vm = c.read(forgotPasswordViewModelProvider.notifier);
      vm.onFormChanged(
        const ForgotPasswordFormData(phoneNumber: '+447700900123'),
      );
      await vm.requestCode();
      expect(auth.resets.single, '+447700900123');
      expect(vm.formState.forgotPasswordStep, ForgotPasswordStep.resetPassword);
      vm.onFormChanged(
        vm.formState.forgotPasswordFormData.copyWith(
          code: '123456',
          newPassword: 'new-example-password',
        ),
      );
      await vm.resetPassword();
      expect(auth.confirms.single.identifier, '+447700900123');
      expect(auth.confirms.single.confirmationCode, '123456');
      expect(auth.confirms.single.newPassword, 'new-example-password');
    },
  );
}
