// Pictures of the entry screens, to compare with prototype v2 (flow "Onboarding & sign-up").
import 'package:cleer/ui/auth/create_account/widgets/create_account_screen.dart';
import 'package:cleer/ui/auth/forgot_password/widgets/forgot_password_screen.dart';
import 'package:cleer/ui/onboarding/widgets/onboarding_screen.dart';
import 'package:cleer/ui/preview/preview_intro_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';
import 'signup_test.dart' show signedOutOverrides;

void main() {
  Future<void> shot(WidgetTester tester, String name, Widget screen) async {
    await pumpScreen(tester, screen, overrides: signedOutOverrides);
    await tester.pump(const Duration(milliseconds: 600));
    await snap(tester, name);
    expect(tester.takeException(), isNull);
  }

  testWidgets('welcome slides', (tester) => shot(tester, 'entry_welcome', const OnboardingScreen()));
  testWidgets('look around first', (tester) => shot(tester, 'entry_preview_intro', const PreviewIntroScreen()));
  testWidgets('phone number', (tester) => shot(tester, 'entry_create_account', const CreateAccountScreen()));
  testWidgets('forgot password', (tester) => shot(tester, 'entry_forgot_password', const ForgotPasswordScreen()));
}
