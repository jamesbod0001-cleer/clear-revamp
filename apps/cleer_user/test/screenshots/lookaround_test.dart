import 'package:cleer/ui/onboarding/widgets/onboarding_screen.dart';
import 'package:cleer/ui/preview/preview_intro_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';
import 'signup_test.dart' show signedOutOverrides;

void main() {
  for (final (name, screen) in <(String, Widget)>[('lookaround_onboarding', const OnboardingScreen()), ('lookaround_intro', const PreviewIntroScreen())]) {
    testWidgets('snapshot $name', (tester) async {
      await pumpScreen(tester, screen, overrides: signedOutOverrides);
      await snap(tester, name);
      expect(tester.takeException(), isNull);
    });
  }
}
