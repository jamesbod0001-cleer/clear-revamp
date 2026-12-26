// Films the three welcome slides frame by frame (25 a second) on the real welcome screen, so the animations can be
// watched without a phone. Frames land in build/shots as onboarding_art<slide>_<nnn>.png.
import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:cleer/ui/onboarding/widgets/onboarding_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';
import 'signup_test.dart' show signedOutOverrides;

void main() {
  testWidgets('the three welcome slides: safe, parcel with shield and tick, handshake', (tester) async {
    // Any framework error is printed in full where it happens, so a failure says what and where.
    final reportError = FlutterError.onError;
    FlutterError.onError = (details) {
      debugPrint('ONBOARDING ART ERROR: ${details.exceptionAsString()}\n${details.context}\n${details.stack}');
      reportError?.call(details);
    };
    addTearDown(() => FlutterError.onError = reportError);
    await pumpScreen(tester, const OnboardingScreen(), overrides: signedOutOverrides, settled: false);
    // The photographs are decoded before the first frame, as they are from the app's bundle on a phone.
    await tester.runAsync(() async {
      final context = tester.element(find.byType(OnboardingScreen));
      for (final name in ['onboarding_save', 'onboarding_handshake']) {
        await precacheImage(AssetImage('assets/images/$name.webp'), context);
      }
    });
    await tester.pump();
    var clock = 0;
    // Films from [from] to [to] ms on the test's own clock, a frame every 40 ms.
    Future<void> film(String name, int from, int to) async {
      if (from > clock) {
        await tester.pump(Duration(milliseconds: from - clock));
        clock = from;
      }
      var n = 0;
      while (clock <= to) {
        await snap(tester, 'onboarding_${name}_${(n++).toString().padLeft(3, '0')}');
        await tester.pump(const Duration(milliseconds: 40));
        clock += 40;
      }
    }

    LayeredIllustration drawing(int slide) => tester.widget<LayeredIllustration>(
      find.descendant(of: find.byKey(Key('onboarding-art-$slide')), matching: find.byType(LayeredIllustration)),
    );

    // Slide 1 plays as the screen opens. The carousel moves on by itself every 4 seconds, which brings in 2 and 3.
    await film('art1', 0, 1400);
    expect(drawing(1).progress.value, 1);
    await film('art2', 3960, 5600);
    expect(drawing(2).progress.value, 1);
    await film('art3', 7960, 9600);
    expect(drawing(3).progress.value, 1);
    expect(tester.takeException(), isNull);
  });
}
