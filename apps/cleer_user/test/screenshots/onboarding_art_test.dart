// Films the three welcome slides with the finished art: on the welcome screen (phone), in AuthResponsiveLayout
// (tablet and wider) and with reduce motion on. Frames land in build/shots as welcome_*.png.
import 'package:cleer/ui/auth/create_account/widgets/create_account_screen.dart';
import 'package:cleer/ui/auth/widgets/auth_responsive_layout.dart';
import 'package:cleer/ui/core/art/art_pieces.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:cleer/ui/onboarding/widgets/onboarding_screen.dart';
import 'package:cleer/ui/onboarding/widgets/welcome_art_header.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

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

final _signUp = [GoRoute(path: '/create_account', builder: (_, _) => const CreateAccountScreen())];

/// The welcome drawing wherever it is drawn still: in flight, or in the sign-up header.
Size _stillSize(WidgetTester tester) => tester.getSize(find.byType(WelcomeArtStill));

double _textOpacity(WidgetTester tester, int slide) =>
    tester.widget<AnimatedOpacity>(find.byKey(Key('onboarding-text-$slide'))).opacity;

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

  testWidgets(
    'Create an account: the text fades, the drawing shrinks into the sign-up header, and the form works at once',
    (tester) async {
      final platform = debugDefaultTargetPlatformOverride!.name;
      await pumpScreen(tester, const OnboardingScreen(), overrides: signedOutOverrides, extraRoutes: _signUp, settled: false);
      await _ready(tester);
      // On slide 2, with its story played.
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await _play(tester, 1000);
      await _ready(tester);
      await _play(tester, 2200);
      await snap(tester, 'welcome_signup_${platform}_0000ms');
      await tester.tap(find.text('Create an account'));
      await tester.pump();
      int? landed;
      var typed = false;
      for (var ms = 20; ms <= 700; ms += 20) {
        await tester.pump(const Duration(milliseconds: 20));
        if (ms == 100) {
          // Mid-flight the drawing is still big, and the sign-up form already takes a phone number.
          expect(_stillSize(tester).width, greaterThan(WelcomeArtHeader.size * 1.5));
          expect(_textOpacity(tester, 2), lessThan(1));
          await tester.enterText(find.byType(TextField).first, '8035551234');
          typed = true;
        }
        if (landed == null && typed && _stillSize(tester) == const Size.square(WelcomeArtHeader.size)) landed = ms;
        if (ms % 100 == 0) await snap(tester, 'welcome_signup_${platform}_${ms.toString().padLeft(4, '0')}ms');
      }
      debugPrint('[$platform] the drawing landed in the header after $landed ms');
      expect(landed, inInclusiveRange(400, 560), reason: 'about 500 ms');
      expect(
        find.byWidgetPredicate((w) => w is EditableText && w.controller.text.replaceAll(' ', '') == '8035551234'),
        findsOneWidget,
        reason: 'what was typed mid-flight is there',
      );
      final still = tester.widget<WelcomeArtStill>(find.byType(WelcomeArtStill));
      expect(still.slide, 1, reason: 'the drawing that was on screen');
      final container = ProviderScope.containerOf(tester.element(find.byType(CreateAccountScreen)));
      expect(container.read(welcomeArtCarriedProvider), isNull, reason: 'taken once');

      // Back to the welcome slides: the drawing flies home, the text comes back, and the story does not replay.
      GoRouter.of(tester.element(find.byType(CreateAccountScreen))).pop();
      for (var ms = 100; ms <= 700; ms += 100) {
        await _play(tester, 100);
        if (ms <= 300) await snap(tester, 'welcome_signup_${platform}_back_${ms.toString().padLeft(4, '0')}ms');
      }
      expect(_textOpacity(tester, 2), 1);
      final home = tester.widget<LayeredIllustration>(
        find.descendant(of: find.byKey(const Key('onboarding-art-2')), matching: find.byType(LayeredIllustration)),
      );
      expect(home.progress.value, 1, reason: 'kept alive under the flight, not replayed');
      expect(find.byType(WelcomeArtStill), findsNothing);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant(const {TargetPlatform.android, TargetPlatform.iOS}),
  );

  testWidgets('Create an account with reduce motion: nothing flies or fades, sign-up shows the finished drawing', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpScreen(tester, const OnboardingScreen(), overrides: signedOutOverrides, extraRoutes: _signUp, settled: false);
    await _ready(tester);
    await tester.tap(find.text('Create an account'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(_textOpacity(tester, 1), 1, reason: 'no fade');
    expect(_stillSize(tester), const Size.square(WelcomeArtHeader.size), reason: 'already small: no flight');
    await _play(tester, 700);
    await _ready(tester);
    await snap(tester, 'welcome_signup_reduced');
    expect(tester.widget<WelcomeArtStill>(find.byType(WelcomeArtStill)).slide, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sign-up opened any other way (Skip) has no welcome drawing', (tester) async {
    await pumpScreen(tester, const OnboardingScreen(), overrides: signedOutOverrides, extraRoutes: _signUp, settled: false);
    await _ready(tester);
    await tester.tap(find.text('Skip'));
    await _play(tester, 700);
    expect(find.byType(CreateAccountScreen), findsOneWidget);
    expect(find.byType(WelcomeArtStill), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
