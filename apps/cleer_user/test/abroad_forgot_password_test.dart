import 'dart:async';

import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/services/sign_in_memory.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/forgot_password/widgets/forgot_password_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'screenshots/harness.dart';

/// Forgot password for someone abroad.
///
/// Sample person: Chidi lives in London and signed up with his email, so his email is the contact Cleer confirmed
/// and the only one a reset code can go to. Amaka is in Lagos and signs in with her phone number.

class _SignedOut extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedOut();
}

final _overrides = [
  authUseCaseProvider.overrideWith(_SignedOut.new),
  connectionStatusProvider.overrideWith((ref) => Stream.value(AppConnectionStatus.connected)),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('what the phone remembers', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('only whether the last sign-in here used an email, and nothing else', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final memory = container.read(signInMemoryProvider);
      expect(await memory.usesEmail(), isFalse, reason: 'a phone nobody has signed in on');
      await memory.remember(email: true);
      expect(await memory.usesEmail(), isTrue);
      expect(await const FlutterSecureStorage().readAll(), {'cleer.auth.signInWith': 'EMAIL'}, reason: 'no address or number is kept');
      await memory.remember(email: false);
      expect(await memory.usesEmail(), isFalse);
    });
  });

  group('forgot password', () {
    testWidgets('opens on email for someone who signs in with their email, as many people abroad do', (tester) async {
      FlutterSecureStorage.setMockInitialValues({'cleer.auth.signInWith': 'EMAIL'});
      await pumpScreen(tester, const ForgotPasswordScreen(), size: const Size(390, 1000), overrides: _overrides);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('email_field')), findsOneWidget);
      expect(find.byKey(const ValueKey('phone_field')), findsNothing);
      expect(
        find.text('Enter the phone number or email you confirmed when you signed up. We’ll send a 6-digit code to reset it.'),
        findsOneWidget,
      );
      // The other way in is still one tap away.
      expect(find.text('Use Phone Instead'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('opens on phone for someone who signs in with their number, with the country picker for numbers abroad', (tester) async {
      FlutterSecureStorage.setMockInitialValues({'cleer.auth.signInWith': 'PHONE'});
      await pumpScreen(tester, const ForgotPasswordScreen(), size: const Size(390, 1000), overrides: _overrides);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('phone_field')), findsOneWidget);
      expect(find.byKey(const ValueKey('email_field')), findsNothing);
      expect(find.text('NG +234'), findsOneWidget);
      expect(find.text('Use Email Instead'), findsOneWidget);
    });

    testWidgets('a phone nobody has signed in on opens on phone, as before', (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      await pumpScreen(tester, const ForgotPasswordScreen(), size: const Size(390, 1000), overrides: _overrides);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('phone_field')), findsOneWidget);
    });
  });
}
