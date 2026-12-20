// Pictures of the entry screens, to compare with prototype v2 (flow "Onboarding & sign-up").
import 'package:cleer/ui/auth/create_account/widgets/create_account_screen.dart';
import 'package:cleer/ui/auth/forgot_password/widgets/forgot_password_screen.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/guide/guide_screen.dart';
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
  testWidgets('guides: chooser, then a guide step by step to the end', (tester) async {
    await pumpScreen(tester, const GuideScreen(), overrides: signedOutOverrides);
    await snap(tester, 'guide_choose');
    for (final kind in GuideKind.values) {
      await tester.tap(find.byKey(Key('guide-${kind.name}')));
      await tester.pumpAndSettle();
      await snap(tester, 'guide_${kind.name}_1');
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(const Key('guide-next')));
        await tester.pumpAndSettle();
      }
      await snap(tester, 'guide_${kind.name}_4');
      expect(find.text(tr.gdGotIt), findsOneWidget);
      // Back three steps, then "Other guides" returns to the chooser.
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.byKey(const Key('guide-secondary')));
        await tester.pumpAndSettle();
      }
      expect(find.text(tr.gdTitle), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });
  testWidgets('guides fit a short phone', (tester) async {
    await pumpScreen(tester, const GuideScreen(kind: GuideKind.buying), size: const Size(320, 568), overrides: signedOutOverrides);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('forgot password', (tester) => shot(tester, 'entry_forgot_password', const ForgotPasswordScreen()));
}
