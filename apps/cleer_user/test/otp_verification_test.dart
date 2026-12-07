import 'dart:async';
import 'package:cleer/ui/auth/widgets/sms_consent_dialog.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/v6/v6_providers.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/abroad/abroad_signup_screens.dart';
import 'package:cleer/ui/auth/verify_phone_number/models/verification_details.dart';
import 'package:cleer/ui/auth/verify_phone_number/view_model/verify_phone_number_view_model.dart';
import 'package:cleer/ui/auth/verify_phone_number/widgets/verify_phone_number_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/sign_up_result/sign_up_result.dart';
import 'package:cleer_ui/widgets/code_pinput.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';
import 'screenshots/harness.dart';
import 'screenshots/signup_test.dart' show signedOutOverrides;

class _Auth extends AuthUseCase {
  int calls = 0;
  final pending = Completer<void>();
  @override
  FutureOr<AuthState> build() => const AuthState.signedOut();
  @override
  Future<ResultDart<SignUpDomainResult, AuthFailure>> confirmSignUp(
    ConfirmSignUpParams p,
  ) async {
    calls++;
    await pending.future;
    return const Failure(AuthFailure.unknown(code: 'SIGNUP_SESSION_EXPIRED'));
  }
}

class _Abroad extends AbroadSignupNotifier {
  @override
  AbroadSignup? build() => const AbroadSignup(
    countryIso: 'US',
    phone: '4695550123',
    email: 'test@example.com',
    channel: OtpChannel.sms,
  );
}

class _EmailAbroad extends AbroadSignupNotifier {
  @override
  AbroadSignup? build() => const AbroadSignup(
    countryIso: 'US',
    phone: '4695550123',
    email: 'test@example.com',
    channel: OtpChannel.email,
  );
}

class _EmailAuth extends AuthUseCase {
  SignUpParams? request;
  @override
  FutureOr<AuthState> build() => const AuthState.signedOut();
  @override
  Future<ResultDart<SignUpDomainResult, AuthFailure>> signUp(
    SignUpParams p,
  ) async {
    request = p;
    return const Failure(
      AuthFailure.unknown(code: 'SIGNUP_REQUEST_IN_PROGRESS'),
    );
  }
}

void main() {
  testWidgets(
    'missing signup state is explained without falsely labelling the OTP invalid',
    (tester) async {
      final auth = _Auth();
      await pumpScreen(
        tester,
        const VerifyPhoneNumberScreen(
          details: VerificationDetails(
            username: '+14695550123',
            destination: '+1***0123',
            deliveryMedium: 'SMS',
          ),
        ),
        overrides: [
          authUseCaseProvider.overrideWith(() => auth),
          connectionStatusProvider.overrideWith(
            (ref) => Stream.value(AppConnectionStatus.connected),
          ),
        ],
      );
      final c = ProviderScope.containerOf(
        tester.element(find.byType(VerifyPhoneNumberScreen)),
      );
      final vm = c.read(verifyPhoneNumberViewModelProvider.notifier);
      final first = vm.verifyPhoneNumber('+14695550123', '123456');
      await vm.verifyPhoneNumber('+14695550123', '123456');
      await tester.pump();
      expect(auth.calls, 1);
      expect(find.byType(CodePinput), findsOneWidget);
      auth.pending.complete();
      await first;
      await settle(tester);
      expect(
        find.textContaining('This signup session is missing'),
        findsOneWidget,
      );
      expect(find.text('Invalid OTP code.'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'US signup cannot claim delivery readiness while its sender is pending',
    (tester) async {
      await pumpScreen(
        tester,
        AbroadDetailsScreen(onContinue: () {}, onUseNigerianNumber: () {}),
        overrides: [
          ...signedOutOverrides,
          abroadSignupProvider.overrideWith(_Abroad.new),
          paymentConfigurationProvider.overrideWith(
            (ref) async => {'nanpSmsReady': false},
          ),
        ],
        size: const Size(900, 1200),
      );
      expect(
        find.textContaining(
          'US and Canada phone signup is temporarily unavailable',
        ),
        findsOneWidget,
      );
      expect(find.text('WhatsApp'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'availability refresh keeps details and legal links stay below the primary action',
    (tester) async {
      var lookups = 0;
      await pumpScreen(
        tester,
        AbroadDetailsScreen(onContinue: () {}, onUseNigerianNumber: () {}),
        overrides: [
          ...signedOutOverrides,
          abroadSignupProvider.overrideWith(_Abroad.new),
          paymentConfigurationProvider.overrideWith(
            (ref) async => {'nanpSmsReady': ++lookups > 1},
          ),
        ],
        size: const Size(900, 1200),
      );
      expect(find.byTooltip('United States'), findsOneWidget);
      expect(find.text('Check availability'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        '4695550123',
      );
      await snap(tester, 'abroad-signup-pending-desktop');
      await tester.ensureVisible(find.text('Check availability'));
      await tester.tap(find.text('Check availability'));
      await settle(tester);
      expect(lookups, 2);
      expect(find.text('Continue'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        '4695550123',
      );
      final footer = find.byType(SmsProgramLinks);
      expect(tester.widget<SmsProgramLinks>(footer).compact, true);
      expect(
        tester.getTopLeft(footer).dy,
        greaterThan(
          tester
              .getBottomLeft(find.widgetWithText(FilledButton, 'Continue'))
              .dy,
        ),
      );
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await settle(tester);
      expect(find.byType(SmsConsentDialog), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await settle(tester);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'pending international signup fits mobile and preserves an actionable status',
    (tester) async {
      await pumpScreen(
        tester,
        AbroadDetailsScreen(onContinue: () {}, onUseNigerianNumber: () {}),
        overrides: [
          ...signedOutOverrides,
          abroadSignupProvider.overrideWith(_Abroad.new),
          paymentConfigurationProvider.overrideWith(
            (ref) async => {'nanpSmsReady': false},
          ),
        ],
        size: const Size(390, 1200),
      );
      await snap(tester, 'abroad-signup-pending-mobile');
      expect(
        find.text('Phone verification is not available yet'),
        findsOneWidget,
      );
      expect(find.text('Check availability'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'US email signup stays available while SMS is held and does not ask for SMS consent',
    (tester) async {
      final auth = _EmailAuth();
      await pumpScreen(
        tester,
        AbroadDetailsScreen(onContinue: () {}, onUseNigerianNumber: () {}),
        overrides: [
          ...signedOutOverrides.skip(1),
          authUseCaseProvider.overrideWith(() => auth),
          abroadSignupProvider.overrideWith(_EmailAbroad.new),
          paymentConfigurationProvider.overrideWith(
            (ref) async => {
              'nanpSmsReady': false,
              'emailSignupEnabled': true,
              'whatsappOtpEnabled': false,
            },
          ),
        ],
        size: const Size(900, 1400),
      );
      expect(find.text('Check availability'), findsNothing);
      expect(find.text('Email'), findsWidgets);
      expect(find.text('WhatsApp'), findsOneWidget);
      await snap(tester, 'abroad-signup-email-desktop');
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await settle(tester);
      expect(auth.request?.otpChannel, 'EMAIL');
      expect(auth.request?.phoneNumber, '+14695550123');
      expect(find.byType(SmsConsentDialog), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
