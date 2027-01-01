// Opening the app: while the start-up check hasn't said whether someone is signed in, the onboarding page shows the
// splash, not its "Create an account" / "I already have an account" buttons. A signed-in person therefore goes from the
// splash straight to Home. A check that never answers can't keep the app there: after startupHoldLimit the buttons show.
import 'dart:async';

import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/onboarding/widgets/onboarding_screen.dart';
import 'package:cleer_ui/l10n/generated/ui_localizations.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'screenshots/harness.dart';
import 'screenshots/signup_test.dart' show signedOutOverrides;

/// A start-up check that is still running (as on a slow network).
class _Checking extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => Completer<AuthState>().future;
}

/// A start-up check that answers "signed out" after [delay].
class _SignedOutLater extends AuthUseCase {
  _SignedOutLater(this.delay);
  final Duration delay;
  @override
  FutureOr<AuthState> build() => Future.delayed(delay, () => const AuthState.signedOut());
}

/// The shared signed-out setup without its sign-in state, which each test sets itself.
final _rest = signedOutOverrides.skip(1).toList();

final _buttons = find.byType(OutlinedButton);
final _splash = find.byKey(const Key('startup-brand'));

void main() {
  setUp(resetStartupHold);

  testWidgets('while the check runs: the splash, not the sign-up buttons', (tester) async {
    await pumpScreen(
      tester,
      const OnboardingScreen(),
      overrides: [..._rest, authUseCaseProvider.overrideWith(_Checking.new)],
      settled: false,
    );
    await tester.pump(const Duration(seconds: 2));
    expect(_splash, findsOneWidget);
    expect(_buttons, findsNothing);
  });

  testWidgets('signed out: the buttons as soon as the check says so', (tester) async {
    await pumpScreen(
      tester,
      const OnboardingScreen(),
      overrides: [..._rest, authUseCaseProvider.overrideWith(() => _SignedOutLater(const Duration(seconds: 1)))],
      settled: false,
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(_splash, findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(_splash, findsNothing);
    expect(_buttons, findsOneWidget);
  });

  testWidgets('a check that never answers shows the buttons after the limit', (tester) async {
    // The translations load first, so the page (and its limit) starts a few frames after the app: wait for it, not
    // moving the clock more than a frame at a time, then time the limit from there.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [..._rest, authUseCaseProvider.overrideWith(_Checking.new)],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          localizationsDelegates: [
            ...AppLocalizations.localizationsDelegates,
            ...UiLocalizations.localizationsDelegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const OnboardingScreen(),
        ),
      ),
    );
    for (var i = 0; i < 300 && _splash.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(_splash, findsOneWidget);
    await tester.pump(startupHoldLimit - const Duration(seconds: 1));
    expect(_splash, findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2)); // the buttons fade in
    expect(_splash, findsNothing);
    expect(_buttons, findsOneWidget);
  });

  testWidgets('already signed out at first build: no splash at all', (tester) async {
    await pumpScreen(tester, const OnboardingScreen(), overrides: signedOutOverrides, settled: false);
    await tester.pump();
    expect(_splash, findsNothing);
    await tester.pump(const Duration(seconds: 2)); // the buttons fade in
    expect(_buttons, findsOneWidget);
  });
}
