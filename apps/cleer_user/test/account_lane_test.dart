import 'dart:async';

import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/router.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/login/widgets/login_screen.dart';
import 'package:cleer/ui/auth/quick_unlock/widgets/quick_unlock_screen.dart';
import 'package:cleer/ui/auth/verify_phone_number/models/verification_details.dart';
import 'package:cleer/ui/auth/widgets/sms_consent_dialog.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/levels/widgets/levels_screen.dart';
import 'package:cleer/ui/profile/close_account/exit_survey_sheet.dart';
import 'package:cleer/ui/profile/payout_destination/view_model/payout_destination_view_model.dart';
import 'package:cleer/ui/splash/widgets/splash_screen.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/sign_in_result/sign_in_result.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

const _identity = AuthIdentity(
  userId: 'ada',
  identityId: 'identity',
  firstName: 'Nun-Dada',
  lastName: 'Okoro',
  phoneNumber: '+2348031234567',
);
const _user = User(
  id: 'ada',
  identityId: 'identity',
  phoneNumber: '+2348031234567',
  firstName: 'Nun-Dada',
  lastName: 'Okoro',
  flutterwaveCustomerId: '',
);

class _FixedAuth extends AuthUseCase {
  _FixedAuth(this.initial);
  final AuthState initial;
  int retries = 0;
  @override
  FutureOr<AuthState> build() => initial;
  void fail() => state = AsyncError<AuthState>(StateError('offline'), StackTrace.current);
  @override
  Future<void> retryStartup() async {
    retries++;
    state = const AsyncData(AuthState.signedOut());
  }
}

class _AuthRepo implements AuthRepository {
  bool signedIn = false;
  @override
  Stream<AppAuthStatus> get authStatus => const Stream.empty();
  @override
  Future<ResultDart<bool, AuthFailure>> isSignedIn() async => Success(signedIn);
  @override
  Future<ResultDart<SignInDomainResult, AuthFailure>> signInUser(SignInParams params) async {
    signedIn = true;
    return const Success(SignInDomainResult.success());
  }

  @override
  Future<ResultDart<AuthIdentity, AuthFailure>> getAuthIdentity() async => const Success(_identity);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Users implements UserRepository {
  @override
  Future<ResultDart<User, DataFailure>> getOrCreateUserProfile(User user) async => const Success(_user);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Rails implements FlutterwaveRepository {
  String accountName = 'NUNDADA OKORO';
  @override
  Future<ResultDart<String, DataFailure>> resolveAccount(ResolveAccountParams params) async => Success(accountName);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Transactions implements TransactionRepository {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Growth implements GrowthRepository {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Kyc extends Fake implements KycRepository {
  final actions = <(String, Map<String, dynamic>)>[];
  List<BusinessVerificationInfo> businesses = const [];
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> accountAction(
    String action, [
    Map<String, dynamic> payload = const {},
  ]) async {
    actions.add((action, payload));
    return const Success({'ok': true, 'resumed': true});
  }

  @override
  Future<ResultDart<List<BusinessVerificationInfo>, DataFailure>> myBusinessVerifications(String userId) async =>
      Success(businesses);
}

class _Profile extends UserProfile {
  @override
  FutureOr<User?> build() => _user;
}

/// Where the router sends this address, without building the page.
Future<String> _land(WidgetTester tester, ProviderContainer c, String location, {Object? extra}) async {
  await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
  final router = c.read(routerProvider);
  final matches = await tester.runAsync(
    () => router.routeInformationParser.parseRouteInformationWithDependencies(
      RouteInformation(
        uri: Uri.parse(location),
        state: RouteInformationState<void>(extra: extra, type: NavigatingType.go),
      ),
      tester.element(find.byType(SizedBox)),
    ),
  );
  return matches!.uri.path;
}

ProviderContainer _routerContainer(AuthState auth, {bool biometrics = false}) {
  final c = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      authUseCaseProvider.overrideWith(() => _FixedAuth(auth)),
      biometricEnabledProvider.overrideWith((ref) async => biometrics),
      accountLimitProvider.overrideWith(
        (ref) async => const AccountLimit(tier: KycTier.phone, limit: 10000, used: 0, remaining: 10000),
      ),
    ],
  );
  addTearDown(c.dispose);
  final sub = c.listen(routerProvider, (_, _) {});
  addTearDown(sub.close);
  return c;
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('quick unlock', () {
    testWidgets('a locked session can still reach password sign-in and password reset', (tester) async {
      final c = _routerContainer(const AuthState.signedIn(identity: _identity), biometrics: true);
      await tester.runAsync(() => c.read(biometricEnabledProvider.future));
      await tester.runAsync(() => c.read(authUseCaseProvider.future));
      expect(await _land(tester, c, '/home'), '/unlock');
      expect(await _land(tester, c, '/login'), '/login');
      expect(await _land(tester, c, '/login/forgot_password'), '/login/forgot_password');
      c.read(sessionUnlockedProvider.notifier).unlock();
      expect(await _land(tester, c, '/home'), '/home');
      expect(await _land(tester, c, '/login'), '/home');
      await tester.pump(const Duration(milliseconds: 10));
    });

    test('quick unlock belongs to the account that turned it on', () async {
      String? current = 'owner';
      final service = BiometricService(LocalAuthentication(), const FlutterSecureStorage(), currentUserId: () => current);
      await service.setEnabled(true);
      expect(await service.releaseIfNotOwner('owner'), isFalse);
      expect(await service.isEnabled(), isTrue);
      expect(await service.releaseIfNotOwner('someone-else'), isTrue);
      expect(await service.isEnabled(), isFalse);
      expect(await service.releaseIfNotOwner('someone-else'), isFalse);
    });

    test('a correct password unlocks the launch, frees another person’s quick unlock and ends a pause', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      FlutterSecureStorage.setMockInitialValues({
        'cleer.biometric.enabled': 'true',
        'cleer.biometric.owner': 'previous-owner',
      });
      final kyc = _Kyc();
      final c = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          authRepositoryProvider.overrideWithValue(_AuthRepo()),
          userRepositoryProvider.overrideWithValue(_Users()),
          flutterwaveRepositoryProvider.overrideWithValue(_Rails()),
          growthRepositoryProvider.overrideWithValue(_Growth()),
          kycRepositoryProvider.overrideWithValue(kyc),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(authUseCaseProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(authUseCaseProvider.future);
      await Future<void>.delayed(Duration.zero);
      expect(await c.read(biometricEnabledProvider.future), isTrue);
      expect(c.read(sessionUnlockedProvider), isFalse);

      final result = await c
          .read(authUseCaseProvider.notifier)
          .signIn(const SignInParams(identifier: '+2348031234567', password: 'correct-password'));
      await Future<void>.delayed(Duration.zero);

      expect(result.getOrNull(), const SignInDomainResult.success());
      expect(c.read(authUseCaseProvider).value?.isAuthenticated, isTrue);
      expect(c.read(sessionUnlockedProvider), isTrue);
      expect(await c.read(biometricEnabledProvider.future), isFalse);
      // The resume goes once the phone's name has been read (none in a test).
      for (var i = 0; i < 50 && kyc.actions.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(kyc.actions.single.$1, 'resume');
      expect(kyc.actions.single.$2, {'onSignIn': true});
    });

    testWidgets('the login page offers biometrics only when there is a session to unlock', (tester) async {
      await pumpScreen(
        tester,
        const LoginScreen(),
        size: const Size(390, 1000),
        overrides: [
          authUseCaseProvider.overrideWith(() => _FixedAuth(const AuthState.signedOut())),
          connectionStatusProvider.overrideWith((ref) => Stream.value(AppConnectionStatus.connected)),
          biometricEnabledProvider.overrideWith((ref) async => true),
        ],
      );
      expect(find.text(tr.logInWithBiometrics), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('sign-up routing', () {
    testWidgets('terms and privacy open from Create password; the ID step waits for the name', (tester) async {
      final c = _routerContainer(const AuthState.signedIn(identity: _identity, requiresPasswordSetup: true));
      await tester.runAsync(() => c.read(authUseCaseProvider.future));
      expect(await _land(tester, c, '/policy/tos'), '/policy/tos');
      expect(await _land(tester, c, '/policy/privacy'), '/policy/privacy');
      expect(await _land(tester, c, '/home'), '/create_password');
      expect(await _land(tester, c, '/signup/verify_id'), '/create_password');
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets('the code page without its details (a reload) starts again instead of crashing', (tester) async {
      final c = _routerContainer(const AuthState.signedOut());
      await tester.runAsync(() => c.read(authUseCaseProvider.future));
      expect(await _land(tester, c, '/verify_phone'), '/create_account');
      const details = VerificationDetails(username: '+2348031234567', destination: '+234***4567', deliveryMedium: 'SMS');
      expect(await _land(tester, c, '/verify_phone', extra: details), '/verify_phone');
      await tester.pump(const Duration(milliseconds: 10));
    });
  });

  testWidgets('a failed start-up check says so and offers another try, not the sign-up page', (tester) async {
    final auth = _FixedAuth(const AuthState.unknown());
    await pumpScreen(
      tester,
      const SplashScreen(),
      overrides: [authUseCaseProvider.overrideWith(() => auth)],
      extraRoutes: [
        GoRoute(path: '/onboarding', builder: (_, _) => const Text('onboarding')),
        GoRoute(path: '/create_account', builder: (_, _) => const Text('create account')),
      ],
    );
    // Still checking: the opening screen as designed, with nothing to act on.
    expect(find.text(tr.splashTagline), findsOneWidget);
    expect(find.text(tr.tryAgain), findsNothing);
    auth.fail();
    await settle(tester);
    expect(find.text('onboarding'), findsNothing);
    expect(find.text('create account'), findsNothing);
    expect(find.text(tr.startupCheckFailed), findsOneWidget);
    await tester.tap(find.text(tr.tryAgain));
    await settle(tester);
    expect(auth.retries, 1);
    expect(find.text('onboarding'), findsOneWidget);
  });

  testWidgets('closing an account asks first, then needs the password; a wrong one says so and closes nothing', (tester) async {
    final tries = <(ExitReason?, String, String?)>[];
    var closedAfter = 0;
    await pumpScreen(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => ExitSurveySheet.show(
              context,
              ExitSurveySheet(
                onPause: () async {},
                onCloseAnyway: (reason, password, code) async {
                  tries.add((reason, password, code));
                  return password == 'Market-day-2026' ? null : tr.closeAccountWrongPassword;
                },
                onClosed: () async => closedAfter++,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
      size: const Size(390, 1000),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.tap(find.text(tr.closeMyAccountAnyway));
    await settle(tester);
    expect(find.text(tr.closeAccountConfirmBody), findsOneWidget);
    await tester.tap(find.text(tr.keepMyAccount));
    await settle(tester);
    expect(tries, isEmpty);
    expect(find.text(tr.closeMyAccountAnyway), findsOneWidget);

    await tester.tap(find.text(tr.closeMyAccountAnyway));
    await settle(tester);
    await tester.tap(find.text(tr.closeAccountConfirmAction));
    await settle(tester);
    // Nothing is sent until the password is typed.
    expect(find.text(tr.closeAccountPasswordBody), findsOneWidget);
    expect(tester.widget<TextButton>(find.byKey(const Key('close-account-password-confirm'))).onPressed, isNull);
    expect(tries, isEmpty);

    await tester.enterText(find.byKey(const Key('close-account-password-field')), 'not-it');
    await settle(tester);
    await tester.tap(find.byKey(const Key('close-account-password-confirm')));
    await settle(tester);
    expect(find.text('That password isn’t right. Check it and try again.'), findsOneWidget);
    expect(closedAfter, 0, reason: 'the account is still open and the box stays for another try');

    await tester.enterText(find.byKey(const Key('close-account-password-field')), 'Market-day-2026');
    await settle(tester);
    await tester.tap(find.byKey(const Key('close-account-password-confirm')));
    await settle(tester);
    expect(tries.map((t) => t.$2), ['not-it', 'Market-day-2026']);
    expect(tries.last.$3, isNull, reason: 'no authenticator code was typed');
    expect(closedAfter, 1);
    expect(find.byKey(const Key('close-account-password')), findsNothing);
    expect(find.text(tr.closeMyAccountAnyway), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('settings no longer promise fee-free promos: Cleer never pays a deal\'s fee', () {
    expect(tr.offersReferralNewsSub.toLowerCase(), isNot(contains('fee-free')));
  });

  group('payout account', () {
    /// The verified account name, or null when the account is refused. The server applies the payout name rule
    /// (tested in amplify/tests/money-trust.test.ts); here `server` stands in for its answer.
    Future<String?> resolve(Map<String, dynamic> server) async {
      final c = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          userProfileProvider.overrideWith(_Profile.new),
          flutterwaveRepositoryProvider.overrideWithValue(_Rails()),
          userRepositoryProvider.overrideWithValue(_Users()),
          transactionRepositoryProvider.overrideWithValue(_Transactions()),
          kycRepositoryProvider.overrideWithValue(_Kyc()),
          payoutAccountCheckProvider.overrideWithValue((_, _) async => server),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(payoutDestinationViewModelProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(userProfileProvider.future);
      final vm = c.read(payoutDestinationViewModelProvider.notifier)..updateResolutionTargets('058', '0123456789');
      final command = vm.resolveAccountForPayoutDestinationCommand;
      Object? refused;
      command.errors.addListener(() => refused = command.errors.value?.error ?? refused);
      command.run(const ResolveAccountParams(bankCode: '058', accountNumber: '0123456789'));
      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(command.isRunning.value, isFalse);
      if (refused != null) expect(refused, isA<DataFailure>());
      return refused == null ? command.value : null;
    }

    test('an account the server says is in the customer’s name is accepted with the bank’s own spelling', () async {
      expect(await resolve({'ok': true, 'bankName': 'NUNDADA OKORO', 'expected': 'Nnenna Okoro'}), 'NUNDADA OKORO');
    });

    test('an account the server refuses is refused, and no stranger’s name is shown', () async {
      expect(await resolve({'ok': false, 'bankName': null, 'expected': 'Nnenna Okoro'}), isNull);
    });

    test('Profile shows the newest account, the one shop and link orders are paid to', () {
      PayoutDestination bank(String number, DateTime? at) =>
          PayoutDestination(accountNumber: number, bankCode: '058', bankName: 'Test Bank', accountName: 'ADA OBI', createdAt: at);
      final old = bank('1', DateTime(2026, 1, 1)), recent = bank('2', DateTime(2026, 6, 1));
      expect(latestPayoutDestination([old, recent]), recent);
      expect(latestPayoutDestination([recent, old]), recent);
      expect(latestPayoutDestination([bank('3', null)])?.accountNumber, '3');
      expect(latestPayoutDestination(const []), isNull);
    });
  });

  test('SMS terms and privacy open on the site the build belongs to, never a fixed testing address', () {
    expect('${smsProgramPage('terms', siteOrigin: 'https://app.cleerpayments.com')}', 'https://app.cleerpayments.com/sms/terms.html');
    expect('${smsProgramPage('privacy')}', '${AppConfig.appBaseUrl}/sms/privacy.html');
  });

  test('the level shown is the level the server grants', () {
    expect(cleerLevelFor(completed: 30, lostDisputes: 1, tier: KycTier.nin), CleerLevel.bronze);
    expect(cleerLevelFor(completed: 30, lostDisputes: 0, tier: KycTier.phone), CleerLevel.silver);
    expect(cleerLevelFor(completed: 60, lostDisputes: 0, tier: KycTier.phone), CleerLevel.silver);
    expect(cleerLevelFor(completed: 60, lostDisputes: 1, tier: KycTier.nin), CleerLevel.gold);
    expect(cleerLevelFor(completed: 250, lostDisputes: 0, tier: KycTier.nin), CleerLevel.gold);
    expect(cleerLevelFor(completed: 250, lostDisputes: 0, tier: KycTier.business), CleerLevel.platinum);
  });
}
