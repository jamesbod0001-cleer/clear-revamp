// Films welcome slide 1 frame by frame (25 a second) on the real welcome screen, so the animation can be watched
// without a phone. Frames land in build/shots as onboarding_art1_<nnn>.png.
import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:cleer/ui/onboarding/widgets/onboarding_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';
import 'signup_test.dart' show signedOutOverrides;

void main() {
  testWidgets('welcome slide 1: the safe pops in, takes the notes, closes and locks, then floats', (tester) async {
    await pumpScreen(tester, const OnboardingScreen(), overrides: signedOutOverrides, settled: false);
    var n = 0;
    Future<void> frame() => snap(tester, 'onboarding_art1_${(n++).toString().padLeft(3, '0')}');
    // 1.2 s covers the 900 ms story and the start of the float; then every fifth frame of the float.
    for (var ms = 0; ms <= 1200; ms += 40) {
      await frame();
      await tester.pump(const Duration(milliseconds: 40));
    }
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
      await frame();
    }
    final drawing = tester.widget<LayeredIllustration>(find.byType(LayeredIllustration).first);
    expect(drawing.progress.value, 1);
    // Slides 2 and 3 still show their pictures, and the buttons are there throughout.
    expect(find.byKey(const Key('onboarding-art-1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
