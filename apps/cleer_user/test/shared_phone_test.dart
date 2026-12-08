import 'dart:async';

import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/providers/notification_settings_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/domain/services/home_privacy.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/profile/account_security/widgets/account_security_screen.dart';
import 'package:cleer/ui/profile/account_security/widgets/shared_phone_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart' show Override;

import 'screenshots/harness.dart';

/// Profile → Account & Security: the rows the design lists, and the shared-phone page each switch of which is the
/// real setting.

class _Auth extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedOut();
}

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}

class _Me extends UserProfile {
  _Me(this.user);
  final User user;
  @override
  User build() => user;
}

List<Override> _signedIn({User? user, bool hideDetails = false}) => [
      authUseCaseProvider.overrideWith(_Auth.new),
      connectionStatusProvider.overrideWith((ref) => Stream.value(AppConnectionStatus.connected)),
      guestModeProvider.overrideWith(_GuestOff.new),
      userProfileProvider.overrideWith(() => _Me(user ?? SampleData.guestUser)),
      biometricEnabledProvider.overrideWith((ref) async => false),
      notificationSettingsProvider.overrideWith(
        (ref) async => NotificationSettings(const {'push': true, 'email': false, 'sms': false}, const {'push': true, 'email': true, 'sms': true}, hideDetails: hideDetails),
      ),
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('hide amounts on Home', () {
    test('is off until switched on, and is remembered on the phone', () async {
      final first = ProviderContainer();
      addTearDown(first.dispose);
      expect(await first.read(hideAmountsProvider.future), false);
      await first.read(hideAmountsProvider.notifier).set(true);
      expect(first.read(hideAmountsProvider).value, true);

      // A fresh start of the app on the same phone still has it.
      final later = ProviderContainer();
      addTearDown(later.dispose);
      expect(await later.read(hideAmountsProvider.future), true);
      await later.read(hideAmountsProvider.notifier).set(false);
      final again = ProviderContainer();
      addTearDown(again.dispose);
      expect(await again.read(hideAmountsProvider.future), false);
    });

    test('the eye shows amounts until it is tapped again, and switching the setting on hides them at once', () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(hideAmountsProvider.future);
      expect(c.read(amountsShownProvider), false);
      c.read(amountsShownProvider.notifier).toggle();
      expect(c.read(amountsShownProvider), true);
      await c.read(hideAmountsProvider.notifier).set(true);
      expect(c.read(amountsShownProvider), false);
    });
  });

  group('shared phone page', () {
    testWidgets('lists each protection with what it does', (tester) async {
      await pumpScreen(tester, const SharedPhoneScreen(), overrides: _signedIn());
      expect(find.text('Shared phone'), findsOneWidget);
      expect(find.text('If family or shop staff also use this phone, turn these on.'), findsOneWidget);
      expect(find.text('Lock Cleer every time it closes'), findsOneWidget);
      expect(find.text('Fingerprint or face to open'), findsOneWidget);
      expect(find.text('Ask again before money moves'), findsOneWidget);
      expect(find.text('Fingerprint, face or password before paying or changing a bank'), findsOneWidget);
      expect(tester.widget<Switch>(find.byKey(const Key('shared-ask-again'))).value, false);
      expect(find.text('Hide amounts on Home'), findsOneWidget);
      expect(find.text('Tap the eye to show them'), findsOneWidget);
      expect(find.text('Hide notification details'), findsOneWidget);
      expect(find.text('Shows “Cleer: You have an update”'), findsOneWidget);
      // Releasing is not on a switch: the server asks for the password every time.
      expect(find.text('Releasing money always needs your password. Cleer never saves it on the phone, and a new device always needs it.'), findsOneWidget);
      expect(find.text('Sign out on this phone'), findsOneWidget);
      expect(find.byType(Switch), findsNWidgets(4));
      expect(tester.takeException(), isNull);
    });

    testWidgets('hide amounts switches the real setting', (tester) async {
      await pumpScreen(tester, const SharedPhoneScreen(), overrides: _signedIn());
      final container = ProviderScope.containerOf(tester.element(find.byType(SharedPhoneScreen)));
      Switch amounts() => tester.widget<Switch>(find.byKey(const Key('shared-hide-amounts')));
      expect(amounts().value, false);
      await tester.tap(find.byKey(const Key('shared-hide-amounts')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await settle(tester);
      expect(container.read(hideAmountsProvider).value, true);
      expect(amounts().value, true);
    });

    testWidgets('hide notification details shows what is saved on the account', (tester) async {
      await pumpScreen(tester, const SharedPhoneScreen(), overrides: _signedIn(hideDetails: true));
      expect(tester.widget<Switch>(find.byKey(const Key('shared-hide-notifications'))).value, true);
      expect(tester.widget<Switch>(find.byKey(const Key('shared-lock'))).value, false);
    });
  });

  group('account and security rows', () {
    testWidgets('devices, email, password and the shared-phone page are each one tap away', (tester) async {
      final noEmail = SampleData.guestUser.copyWith(email: null, isEmailVerified: false);
      await pumpScreen(
        tester,
        const AccountSecurityScreen(),
        size: const Size(390, 1400),
        overrides: _signedIn(user: noEmail),
        extraRoutes: [
          GoRoute(path: '/profile/shared_phone', builder: (_, __) => const SharedPhoneScreen()),
          GoRoute(path: '/profile/devices', builder: (_, __) => const Scaffold(body: Text('devices page'))),
          GoRoute(path: '/add_email', builder: (_, __) => const Scaffold(body: Text('add email page'))),
        ],
      );
      expect(find.text('Signed-in devices'), findsOneWidget);
      expect(find.text('Manage the phones signed in to your account'), findsOneWidget);
      expect(find.text('Add or verify email'), findsOneWidget);
      expect(find.text('For receipts and account recovery'), findsOneWidget);
      expect(find.text('Change password'), findsOneWidget);
      expect(find.text('Sharing this phone?'), findsOneWidget);
      expect(find.text('Keep each account private'), findsOneWidget);

      await tester.tap(find.byKey(const Key('security-shared-phone')));
      await settle(tester);
      expect(find.byType(SharedPhoneScreen), findsOneWidget);
    });

    testWidgets('with a confirmed email there is no "add or verify" row', (tester) async {
      final confirmed = SampleData.guestUser.copyWith(email: 'ada@example.com', isEmailVerified: true);
      await pumpScreen(tester, const AccountSecurityScreen(), size: const Size(390, 1400), overrides: _signedIn(user: confirmed));
      expect(find.byKey(const Key('security-email')), findsNothing);
      expect(find.text('Sharing this phone?'), findsOneWidget);
    });
  });
}
