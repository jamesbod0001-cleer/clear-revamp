// The layered illustration behind the welcome slides. Fixed pumps only: the gentle float never ends, so
// pumpAndSettle would not return.
import 'package:cleer/ui/onboarding/widgets/illustration/handshake_illustration.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/parcel_illustration.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/photo_illustration.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/safe_illustration.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

  test('slide 1 is built from separate layers, and only the shadow stays on the ground', () {
    expect(safeLayers.map((l) => l.name), ['shadow', 'body', 'inside', 'notes', 'door', 'lock light']);
    expect(safeLayers.where((l) => !l.floats).map((l) => l.name), ['shadow']);
  });

  test('slides 2 and 3 are built from layers too', () {
    expect(parcelLayers.map((l) => l.name), ['shadow', 'box inside', 'shield', 'box', 'flaps', 'tick']);
    expect(handshakeLayers.map((l) => l.name), ['left hand', 'right hand', 'sparkles']);
  });

  testWidgets('every layer paints at every point of the story, at any size', (tester) async {
    final progress = ValueNotifier<double>(0);
    addTearDown(progress.dispose);
    final animation = _Value(progress);
    for (final layers in [safeLayers, parcelLayers, handshakeLayers, lockBadgeLayers, tickBadgeLayers]) {
      for (final side in <double>[40, 180, 300]) {
        await tester.pumpWidget(
          _host(Center(child: SizedBox.square(dimension: side, child: LayeredIllustration(layers: layers, progress: animation)))),
        );
        for (var p = 0.0; p <= 1.0001; p += 0.02) {
          progress.value = p;
          await tester.pump();
          expect(tester.takeException(), isNull, reason: '${layers.first.name}: progress $p at $side px');
        }
      }
    }
  });

  testWidgets('the pieces arrive over about 900 ms, then the drawing floats', (tester) async {
    await tester.pumpWidget(_host(const AnimatedIllustration(layers: safeLayers)));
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
    await tester.pumpWidget(_host(const AnimatedIllustration(layers: safeLayers, active: false)));
    await tester.pump(const Duration(seconds: 2));
    expect(_drawing(tester).progress.value, 0);
    expect(tester.hasRunningAnimations, isFalse);

    await tester.pumpWidget(_host(const AnimatedIllustration(layers: safeLayers)));
    await tester.pump(const Duration(milliseconds: 300));
    final part = _drawing(tester).progress.value;
    expect(part, greaterThan(0.2));
    await tester.pumpWidget(_host(const AnimatedIllustration(layers: safeLayers, active: false)));
    await tester.pump(const Duration(seconds: 2));
    expect(_drawing(tester).progress.value, part);
    expect(tester.hasRunningAnimations, isFalse);

    await tester.pumpWidget(_host(const AnimatedIllustration(layers: safeLayers)));
    await tester.pump(const Duration(seconds: 1));
    expect(_drawing(tester).progress.value, 1);
  });

  testWidgets('with reduce motion on, it is the finished drawing and never moves', (tester) async {
    await tester.pumpWidget(_host(const AnimatedIllustration(layers: safeLayers), reduceMotion: true));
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
    var taps = 0;
    await tester.pumpWidget(
      _host(
        Stack(
          children: [
            Positioned.fill(child: TextButton(onPressed: () => taps++, child: const Text('under'))),
            const Positioned.fill(child: IgnorePointer(child: AnimatedIllustration(layers: safeLayers))),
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
  testWidgets('a photograph plays on the same clocks: it paints at every point, and stands still with reduce motion', (
    tester,
  ) async {
    final progress = ValueNotifier<double>(0);
    addTearDown(progress.dispose);
    const photo = ColoredBox(color: Color(0xFF7A4A1E));
    await tester.pumpWidget(
      _host(PhotoIllustration(photo: photo, badge: lockBadgeLayers, progress: _Value(progress))),
    );
    for (var p = 0.0; p <= 1.0001; p += 0.02) {
      progress.value = p;
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'progress $p');
    }
    expect(find.ancestor(of: find.byType(ColoredBox).last, matching: find.byType(ExcludeSemantics)), findsWidgets);

    await tester.pumpWidget(
      _host(
        IllustrationPlayer(
          builder: (context, progress, drift) =>
              PhotoIllustration(photo: photo, badge: tickBadgeLayers, progress: progress, drift: drift),
        ),
        reduceMotion: true,
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(_drawing(tester).progress.value, 1);
    expect(tester.hasRunningAnimations, isFalse);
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
