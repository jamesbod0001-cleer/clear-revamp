// The layered illustration behind the welcome slides. Fixed pumps only: the gentle float never ends, so
// pumpAndSettle would not return.
import 'dart:ui' as ui;

import 'package:cleer/ui/core/art/art_pieces.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/handshake_illustration.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/parcel_illustration.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/safe_illustration.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child, {bool reduceMotion = false}) => MaterialApp(
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: Scaffold(body: Center(child: SizedBox.square(dimension: 300, child: child))),
    ),
  ),
);

LayeredIllustration _drawing(WidgetTester tester) => tester.widget(find.byType(LayeredIllustration));

/// Loads the sheets, so a drawing starts on its first frame.
Future<void> _loadArt(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(() async {
    for (final a in [SafeArt.asset, ParcelArt.asset, HandshakeArt.asset]) {
      await precacheImage(AssetImage(a), tester.element(find.byType(SizedBox)));
    }
  });
}

void main() {
  test('a piece is 0 before its part of the story, 1 after, and in between on the way', () {
    const half = IllustrationFrame(progress: 0.5, drift: 0);
    expect(half.span(0.6, 0.8), 0);
    expect(half.span(0.1, 0.3), 1);
    expect(half.span(0.25, 0.75), closeTo(0.5, 1e-9));
    // An overshooting curve goes a little past 1 before it settles.
    expect(const IllustrationFrame(progress: 0.7, drift: 0).span(0, 1, Curves.easeOutBack), greaterThan(1));
    expect(const IllustrationFrame(progress: 1, drift: 0).span(0, 1, Curves.easeOutBack), 1);
  });

  test('each slide is built from separate layers, and only the light and the shadow stay on the ground', () {
    expect(safeLayers.map((l) => l.name), ['glow', 'shadow', 'body', 'money', 'door', 'padlock', 'sparkles']);
    expect(parcelLayers.map((l) => l.name), ['glow', 'shadow', 'parcel back', 'shield', 'tick', 'parcel front', 'sparkles']);
    expect(handshakeLayers.map((l) => l.name), ['glow', 'right hand', 'left hand', 'grip', 'coin', 'parcel', 'sparkles']);
    for (final layers in [safeLayers, parcelLayers, handshakeLayers]) {
      expect(layers.where((l) => !l.floats).map((l) => l.name), everyElement(isIn(['glow', 'shadow'])));
    }
  });

  testWidgets('every layer paints at every point of the story and of the fold, at any size', (tester) async {
    final progress = ValueNotifier<double>(0), fold = ValueNotifier<double>(0);
    addTearDown(progress.dispose);
    addTearDown(fold.dispose);
    for (final (asset, layers) in [(SafeArt.asset, safeLayers), (ParcelArt.asset, parcelLayers), (HandshakeArt.asset, handshakeLayers)]) {
      late ui.Image sheet;
      await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec((await rootBundle.load(asset)).buffer.asUint8List());
        sheet = (await codec.getNextFrame()).image;
      });
      addTearDown(sheet.dispose);
      for (final side in <double>[40, 300]) {
        await tester.pumpWidget(
          _host(Center(child: SizedBox.square(dimension: side, child: LayeredIllustration(layers: layers, sheet: sheet, progress: _Value(progress), fold: _Value(fold))))),
        );
        for (var p = 0.0; p <= 1.0001; p += 0.02) {
          progress.value = p;
          await tester.pump();
          expect(tester.takeException(), isNull, reason: '$asset, progress $p at $side px');
        }
        for (var p = 0.0; p <= 1.0001; p += 0.1) {
          fold.value = p;
          await tester.pump();
          expect(tester.takeException(), isNull, reason: '$asset, folded $p at $side px');
        }
        fold.value = 0;
      }
    }
  });

  testWidgets('it follows the finger: builds as its slide comes in, plays, folds away as it goes out, and comes back whole', (tester) async {
    await _loadArt(tester);
    final page = ValueNotifier<double>(0);
    addTearDown(page.dispose);
    Widget slide() => _host(AnimatedIllustration(layers: parcelLayers, asset: ParcelArt.asset, page: page, index: 1, active: page.value.round() == 1));
    await tester.pumpWidget(slide());
    await tester.pump();
    expect(_drawing(tester).progress.value, 0);
    page.value = 0.5;
    await tester.pumpWidget(slide());
    expect(_drawing(tester).progress.value, closeTo(AnimatedIllustration.swipeShare / 2, 0.001));
    page.value = 0.2;
    expect(_drawing(tester).progress.value, closeTo(AnimatedIllustration.swipeShare * 0.2, 0.001), reason: 'and backwards too');
    expect(tester.hasRunningAnimations, isFalse, reason: 'the finger moves it, not a clock');
    page.value = 0.99;
    page.value = 1;
    await tester.pumpWidget(slide());
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump(const Duration(seconds: 2));
    expect(_drawing(tester).progress.value, 1);
    expect(_drawing(tester).fold.value, 0);
    page.value = 1.6;
    await tester.pumpWidget(slide());
    expect(_drawing(tester).fold.value, closeTo(0.6, 0.001));
    expect(tester.hasRunningAnimations, isFalse);
    page.value = 1;
    await tester.pumpWidget(slide());
    expect(_drawing(tester).fold.value, 0);
    expect(_drawing(tester).progress.value, 1, reason: 'it does not start again');
  });

  testWidgets('the pieces arrive over about 900 ms, then the drawing floats', (tester) async {
    await _loadArt(tester);
    await tester.pumpWidget(_host(const AnimatedIllustration(layers: safeLayers, asset: SafeArt.asset, buildDuration: Duration(milliseconds: 900))));
    await tester.pump();
    expect(_drawing(tester).progress.value, 0);
    await tester.pump(const Duration(milliseconds: 450));
    expect(_drawing(tester).progress.value, closeTo(0.5, 0.01));
    await tester.pump(const Duration(milliseconds: 450));
    expect(_drawing(tester).progress.value, 1);
    expect(_drawing(tester).drift.value, 0, reason: 'the float starts from rest');
    // One more frame ends the build; then the float runs: a quarter of its 3.2 s period is the top of the rise.
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 800));
    expect(_drawing(tester).drift.value, closeTo(1, 0.02));
    expect(_drawing(tester).progress.value, 1);
    expect(tester.hasRunningAnimations, isTrue);
  });

  testWidgets('off screen, nothing runs; back on screen, it carries on from where it was', (tester) async {
    await _loadArt(tester);
    await tester.pumpWidget(_host(const AnimatedIllustration(layers: safeLayers, asset: SafeArt.asset, buildDuration: Duration(milliseconds: 900), active: false)));
    await tester.pump(const Duration(seconds: 2));
    expect(_drawing(tester).progress.value, 0);
    expect(tester.hasRunningAnimations, isFalse);

    await tester.pumpWidget(_host(const AnimatedIllustration(layers: safeLayers, asset: SafeArt.asset, buildDuration: Duration(milliseconds: 900))));
    await tester.pump(const Duration(milliseconds: 300));
    final part = _drawing(tester).progress.value;
    expect(part, greaterThan(0.2));
    await tester.pumpWidget(_host(const AnimatedIllustration(layers: safeLayers, asset: SafeArt.asset, buildDuration: Duration(milliseconds: 900), active: false)));
    await tester.pump(const Duration(seconds: 2));
    expect(_drawing(tester).progress.value, part);
    expect(tester.hasRunningAnimations, isFalse);

    await tester.pumpWidget(_host(const AnimatedIllustration(layers: safeLayers, asset: SafeArt.asset, buildDuration: Duration(milliseconds: 900))));
    await tester.pump(const Duration(seconds: 1));
    expect(_drawing(tester).progress.value, 1);
  });

  testWidgets('with reduce motion on, it is the finished drawing and never moves', (tester) async {
    await _loadArt(tester);
    await tester.pumpWidget(_host(const AnimatedIllustration(layers: safeLayers, asset: SafeArt.asset, buildDuration: Duration(milliseconds: 900)), reduceMotion: true));
    expect(_drawing(tester).progress.value, 1);
    expect(_drawing(tester).drift.value, 0);
    await tester.pump(const Duration(seconds: 3));
    expect(_drawing(tester).progress.value, 1);
    expect(_drawing(tester).drift.value, 0);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('it is decoration: hidden from screen readers, painted in its own repaint boundary, and no touch stops at it', (
    tester,
  ) async {
    await _loadArt(tester);
    var taps = 0;
    await tester.pumpWidget(
      _host(
        Stack(
          children: [
            Positioned.fill(child: TextButton(onPressed: () => taps++, child: const Text('under'))),
            const Positioned.fill(child: IgnorePointer(child: AnimatedIllustration(layers: safeLayers, asset: SafeArt.asset, buildDuration: Duration(milliseconds: 900)))),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('under'));
    expect(taps, 1, reason: 'buttons work mid-animation');
    final paint = find.descendant(of: find.byType(LayeredIllustration), matching: find.byType(CustomPaint));
    expect(find.ancestor(of: paint, matching: find.byType(ExcludeSemantics)), findsWidgets);
    expect(
      find.descendant(of: find.byType(LayeredIllustration), matching: find.byType(RepaintBoundary)).evaluate().first.renderObject,
      isA<RenderRepaintBoundary>(),
    );
  });
}

/// A plain value as an animation, to scrub the story by hand.
class _Value extends Animation<double> {
  _Value(this.source);
  final ValueNotifier<double> source;
  @override
  void addListener(VoidCallback listener) => source.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => source.removeListener(listener);
  @override
  void addStatusListener(AnimationStatusListener listener) {}
  @override
  void removeStatusListener(AnimationStatusListener listener) {}
  @override
  AnimationStatus get status => AnimationStatus.forward;
  @override
  double get value => source.value;
}
