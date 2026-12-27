// Films the three welcome slides with the finished art: on the welcome screen (phone), in AuthResponsiveLayout
// (tablet and wider) and with reduce motion on. Frames land in build/shots as welcome_*.png.
import 'package:cleer/ui/auth/widgets/auth_responsive_layout.dart';
import 'package:cleer/ui/core/art/art_pieces.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:cleer/ui/onboarding/widgets/onboarding_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';
import 'signup_test.dart' show signedOutOverrides;

Future<void> _sheets(WidgetTester tester) => tester.runAsync(() async {
      final context = tester.element(find.byType(MaterialApp));
      for (final asset in [SafeArt.asset, ParcelArt.asset, HandshakeArt.asset]) {
        await precacheImage(AssetImage(asset), context);
      }
    });

double _page(WidgetTester tester) => tester.widget<PageView>(find.byType(PageView)).controller!.page!;

/// Lets the picture sheets decode (real time, which a widget test only gives inside runAsync), until every drawing
/// on screen has its sheet. On a phone this is the few milliseconds before the story starts.
Future<void> _ready(WidgetTester tester) async {
  await _sheets(tester);
  for (var i = 0; i < 100; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    final drawings = tester.widgetList<LayeredIllustration>(find.byType(LayeredIllustration));
    if (drawings.isNotEmpty && drawings.every((d) => d.sheet != null)) break;
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
  }
  await tester.pump();
}

/// [ms] of the app's time, a frame every 20 ms, as a phone would draw it.
Future<void> _play(WidgetTester tester, int ms) async {
  for (var t = 0; t < ms; t += 20) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  testWidgets('welcome screen: each slide plays, the art follows the finger, and touching stops the auto-advance', (tester) async {
    await pumpScreen(tester, const OnboardingScreen(), overrides: signedOutOverrides, settled: false);
    await _ready(tester);
    // Slide 1: the safe's story (2.5 s).
    for (var ms = 0; ms <= 2800; ms += 400) {
      await snap(tester, 'welcome_s1_${ms.toString().padLeft(4, '0')}ms');
      await _play(tester, 400);
    }
    // Halfway through a swipe to slide 2: the safe folds up as the parcel grows.
    final gesture = await tester.startGesture(tester.getCenter(find.byType(PageView)));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(-32, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await snap(tester, 'welcome_swipe_1to2_half');
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(-32, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await _play(tester, 500);
    await _ready(tester);
    expect(_page(tester), 1.0);
    for (final ms in [0, 400, 800, 1200, 2000]) {
      await snap(tester, 'welcome_s2_${ms.toString().padLeft(4, '0')}ms');
      await _play(tester, ms == 1200 ? 800 : 400);
    }
    // Touched once: no auto-advance any more, even after much longer than its 4 seconds.
    await _play(tester, 6000);
    expect(_page(tester), 1.0);
    // Back to slide 1 halfway, the other way: the parcel folds as the safe grows back, whole.
    final back = await tester.startGesture(tester.getCenter(find.byType(PageView)));
    for (var i = 0; i < 6; i++) {
      await back.moveBy(const Offset(32, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await snap(tester, 'welcome_swipe_2to1_half');
    for (var i = 0; i < 6; i++) {
      await back.moveBy(const Offset(-32, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await back.up();
    await _play(tester, 500);
    expect(_page(tester), 1.0);
    // On to slide 3.
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await _play(tester, 600);
    await _ready(tester);
    expect(_page(tester), 2.0);
    for (final ms in [0, 400, 800, 1200, 2000]) {
      await snap(tester, 'welcome_s3_${ms.toString().padLeft(4, '0')}ms');
      await _play(tester, ms == 1200 ? 800 : 400);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a touch, the slides move on by themselves every 4 seconds and stop on the last', (tester) async {
    await pumpScreen(tester, const OnboardingScreen(), overrides: signedOutOverrides, settled: false);
    await _ready(tester);
    // Every half second for 20 seconds: when did each slide come in?
    final arrived = <int, int>{};
    for (var t = 500; t <= 20000; t += 500) {
      await tester.pump(const Duration(milliseconds: 500));
      arrived.putIfAbsent(_page(tester).round(), () => t);
    }
    expect(arrived.keys, [0, 1, 2]);
    expect(arrived[1], inInclusiveRange(4000, 5000));
    expect(arrived[2]! - arrived[1]!, inInclusiveRange(3500, 4500));
    expect(_page(tester), 2.0, reason: 'it stops on the last slide');
    expect(tester.takeException(), isNull);
  });

  testWidgets('AuthResponsiveLayout, tablet and wider: the same slides beside the form', (tester) async {
    const form = ColoredBox(color: Colors.white, child: Center(child: Text('Sign-up form')));
    await pumpScreen(tester, const AuthResponsiveLayout(child: form), overrides: signedOutOverrides, size: const Size(1280, 800), settled: false);
    await _ready(tester);
    await _play(tester, 1200);
    await snap(tester, 'welcome_wide_s1_mid');
    await _play(tester, 2000);
    await snap(tester, 'welcome_wide_s1_done');
    for (final slide in [2, 3]) {
      await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
      await _play(tester, 1000);
      await _ready(tester);
      expect(_page(tester), slide - 1.0);
      await _play(tester, 2600);
      await snap(tester, 'welcome_wide_s${slide}_done');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduce motion: the finished drawing at once, never moving', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpScreen(tester, const OnboardingScreen(), overrides: signedOutOverrides, settled: false);
    await _ready(tester);
    await snap(tester, 'welcome_reduced_s1_t0');
    final drawing = tester.widget<LayeredIllustration>(find.byType(LayeredIllustration).first);
    expect((drawing.progress.value, drawing.drift.value), (1.0, 0.0));
    await _play(tester, 1500);
    expect((drawing.progress.value, drawing.drift.value), (1.0, 0.0), reason: 'never moves');
    await snap(tester, 'welcome_reduced_s1_t1500');
    expect(tester.takeException(), isNull);
  });
}
