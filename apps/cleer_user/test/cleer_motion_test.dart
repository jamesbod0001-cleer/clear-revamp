// The shared motion parts (packages/cleer_ui, stage 1). These tests pump fixed times: the ring turns for as long as
// the state is "checking", so pumpAndSettle would never return.
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/l10n/generated/ui_localizations.dart';
import 'package:cleer_ui/widgets/motion/cleer_morph_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

// A controller is done on the first frame after its time is up, so a pump of the exact duration is followed by one
// more millisecond wherever a test waits for what comes next.
const _next = Duration(milliseconds: 1);

Widget _app(Widget child, {bool lessMotion = false}) => MaterialApp(
  localizationsDelegates: UiLocalizations.localizationsDelegates,
  supportedLocales: UiLocalizations.supportedLocales,
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: lessMotion),
      child: Scaffold(body: Center(child: child)),
    ),
  ),
);

CleerMorphPainter _painter(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.descendant(of: find.byType(CleerMorph), matching: find.byType(CustomPaint)))
    .map((p) => p.painter)
    .whereType<CleerMorphPainter>()
    .first;

void main() {
  test('the timings are the ones in the brief', () {
    expect(CleerMotion.quick, const Duration(milliseconds: 100));
    expect(CleerMotion.standard, const Duration(milliseconds: 200));
    expect(CleerMotion.sheetIn, const Duration(milliseconds: 250));
    expect(CleerMotion.sheetOut, const Duration(milliseconds: 200));
    expect(CleerMotion.petals, 6);
    expect(CleerMotion.petalForm, const Duration(milliseconds: 700));
    expect(CleerMotion.petalStagger, const Duration(milliseconds: 40));
    expect(CleerMotion.petalCurve, Curves.easeInOutCubic);
    // One petal's 700 ms plus the 40 ms wait of each of the five after it.
    expect(CleerMotion.ringForm, CleerMotion.petalForm + CleerMotion.petalStagger * (CleerMotion.petals - 1));
    expect(CleerMotion.ringTurn, const Duration(milliseconds: 1600));
    expect(CleerMotion.slowAfter, const Duration(seconds: 8));
    expect(CleerMotion.badgeMerge, const Duration(milliseconds: 450));
    expect(CleerMotion.tickDraw, const Duration(milliseconds: 250));
    expect(CleerMotion.badgePop, const Duration(milliseconds: 250));
    expect(CleerMotion.reduced, const Duration(milliseconds: 150));
    expect(CleerMotion.loaderDelay, const Duration(milliseconds: 300));
    expect(CleerLoaderSize.small.px, 20);
    expect(CleerLoaderSize.large.px, 40);
  });

  testWidgets('idle shows what was there and nothing of the ring', (tester) async {
    await tester.pumpWidget(_app(const CleerMorph(state: CleerMorphState.idle, child: Text('boxes'))));
    expect(find.text('boxes'), findsOneWidget);
    final p = _painter(tester);
    expect(p.form.value, 0);
    expect(p.merge.value, 0);
    expect(p.mark.value, 0);
  });

  testWidgets('checking forms the ring in 900 ms, then turns once every 1.6 s, and never shows success', (
    tester,
  ) async {
    Widget at(CleerMorphState s) => _app(CleerMorph(state: s, child: const Text('boxes')));
    await tester.pumpWidget(at(CleerMorphState.idle));
    await tester.pumpWidget(at(CleerMorphState.checking));
    await tester.pump(const Duration(milliseconds: 450));
    final p = _painter(tester);
    expect(p.form.value, closeTo(0.5, 0.01));
    await tester.pump(const Duration(milliseconds: 450));
    expect(p.form.value, 1);
    await tester.pump(_next);
    await tester.pump(_next);
    final start = p.turn.value;
    await tester.pump(const Duration(milliseconds: 400));
    expect((p.turn.value - start) % 1, closeTo(0.25, 0.01));
    // However long the wait, the badge and the tick stay away until the state says done.
    await tester.pump(const Duration(seconds: 5));
    expect(p.merge.value, 0);
    expect(p.mark.value, 0);
    expect(find.bySemanticsLabel('Checking'), findsOneWidget);
  });

  testWidgets('a wait past 8 seconds slows the ring and changes nothing else', (tester) async {
    Widget at(CleerMorphState s) => _app(CleerMorph(state: s, child: const Text('boxes')));
    await tester.pumpWidget(at(CleerMorphState.idle));
    await tester.pumpWidget(at(CleerMorphState.checking));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump(_next);
    await tester.pump(_next);
    await tester.pump(const Duration(milliseconds: 7200));
    final p = _painter(tester);
    // 8.1 s in: the ring is turning at the slow speed, from where it was.
    await tester.pump(_next);
    final before = p.turn.value;
    await tester.pump(const Duration(milliseconds: 800));
    // 800 ms is a quarter of the slow 3.2 s turn, where it was half of the 1.6 s one.
    expect((p.turn.value - before) % 1, closeTo(0.25, 0.03));
    expect(p.merge.value, 0);
    expect(find.text('boxes'), findsOneWidget);
  });

  testWidgets('done merges the petals (450 ms) and then draws the tick (250 ms)', (tester) async {
    Widget at(CleerMorphState s) => _app(CleerMorph(state: s));
    await tester.pumpWidget(at(CleerMorphState.checking));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump(_next);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpWidget(at(CleerMorphState.done));
    final p = _painter(tester);
    await tester.pump(const Duration(milliseconds: 225));
    expect(p.merge.value, greaterThan(0));
    expect(p.mark.value, 0, reason: 'the tick waits for the badge');
    await tester.pump(const Duration(milliseconds: 225));
    expect(p.merge.value, closeTo(1, 0.001));
    expect(p.mark.value, 0);
    await tester.pump(_next);
    await tester.pump(_next);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(_next);
    expect(p.mark.value, 1);
    expect(find.bySemanticsLabel('Done'), findsOneWidget);
    // It plays once: more time changes nothing.
    await tester.pump(const Duration(seconds: 3));
    expect(p.merge.value, closeTo(1, 0.001));
    expect(p.mark.value, 1);
  });

  testWidgets('opened already done, it is the still badge: nothing plays', (tester) async {
    await tester.pumpWidget(_app(const CleerMorph(state: CleerMorphState.done, mark: CleerBadgeMark.shield)));
    final p = _painter(tester);
    expect(p.form.value, 1);
    expect(p.merge.value, 1);
    expect(p.mark.value, 1);
    expect(p.markKind, CleerBadgeMark.shield);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('failed opens the ring back into what was there, and keeps it', (tester) async {
    var settled = 0;
    final field = TextEditingController(text: '123');
    addTearDown(field.dispose);
    Widget at(CleerMorphState s) => _app(
      CleerMorph(
        state: s,
        onFailedSettled: () => settled++,
        child: SizedBox(width: 200, child: TextField(controller: field)),
      ),
    );
    await tester.pumpWidget(at(CleerMorphState.idle));
    await tester.pumpWidget(at(CleerMorphState.checking));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump(_next);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(at(CleerMorphState.failed));
    final p = _painter(tester);
    await tester.pump(const Duration(milliseconds: 450));
    expect(p.form.value, closeTo(0.5, 0.01));
    expect(settled, 0);
    await tester.pump(const Duration(milliseconds: 450));
    expect(p.form.value, 0);
    await tester.pump(_next);
    expect(p.merge.value, 0, reason: 'a failure never shows the badge');
    expect(settled, 1);
    expect(field.text, '123', reason: 'what was typed is kept');
    expect(find.bySemanticsLabel('That did not go through'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('taps are blocked while checking and open again after a failure', (tester) async {
    var taps = 0;
    Widget at(CleerMorphState s) => _app(
      CleerMorph(
        state: s,
        child: TextButton(onPressed: () => taps++, child: const Text('tap')),
      ),
    );
    await tester.pumpWidget(at(CleerMorphState.checking));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('tap'), warnIfMissed: false);
    expect(taps, 0);
    await tester.pumpWidget(at(CleerMorphState.failed));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump(_next);
    await tester.tap(find.text('tap'));
    expect(taps, 1);
  });

  testWidgets('less motion: no spin and no travel, only a 150 ms cross-fade', (tester) async {
    Widget at(CleerMorphState s) =>
        _app(CleerMorph(state: s, child: const Text('boxes')), lessMotion: true);
    await tester.pumpWidget(at(CleerMorphState.idle));
    await tester.pumpWidget(at(CleerMorphState.checking));
    expect(find.byKey(const ValueKey('cleer-morph-ring')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(_next);
    await tester.pump(_next);
    expect(tester.hasRunningAnimations, isFalse, reason: 'the ring stands still');
    await tester.pumpWidget(at(CleerMorphState.done));
    expect(find.byKey(const ValueKey('cleer-morph-badge')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(_next);
    await tester.pump(_next);
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.bySemanticsLabel('Done'), findsOneWidget);
  });

  testWidgets('the morph paints through one painter inside a repaint boundary', (tester) async {
    await tester.pumpWidget(_app(const CleerMorph(state: CleerMorphState.checking, child: Text('boxes'))));
    await tester.pump(const Duration(milliseconds: 100));
    final paints = find.descendant(of: find.byType(CleerMorph), matching: find.byType(CustomPaint));
    expect(tester.widgetList<CustomPaint>(paints).where((p) => p.painter is CleerMorphPainter), hasLength(1));
    expect(
      find.ancestor(of: paints.first, matching: find.byType(RepaintBoundary)).evaluate().first.renderObject,
      isA<RenderRepaintBoundary>(),
    );
  });

  testWidgets('the code boxes sit in a centred row the petals start from', (tester) async {
    await tester.pumpWidget(
      _app(const CleerMorph(state: CleerMorphState.idle, origin: CleerMorphOrigin.boxes, child: SizedBox())),
    );
    final p = _painter(tester);
    const canvas = Size(400, 64);
    expect(
      tester.getSize(find.descendant(of: find.byType(CleerMorph), matching: find.byType(CustomPaint))),
      canvas,
    );
    expect(p.boxRect(0, canvas), const Rect.fromLTWH(0, 2, 60, 60));
    expect(p.boxRect(5, canvas), const Rect.fromLTWH(340, 2, 60, 60));
  });

  testWidgets('the badge is still unless asked to pop, and pops once', (tester) async {
    await tester.pumpWidget(_app(const CleerBadge()));
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(_app(const CleerBadge(key: ValueKey('pop'), pop: true, semanticLabel: 'Paid')));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(_next);
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.bySemanticsLabel('Paid'), findsOneWidget);
  });

  testWidgets('the loader is 20 or 40 px, waits out its delay, and stops with less motion', (tester) async {
    await tester.pumpWidget(_app(const CleerLoader.small()));
    expect(tester.getSize(find.byType(CleerLoader)), const Size.square(20));
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);

    await tester.pumpWidget(_app(const CleerLoader(key: ValueKey('late'), delay: CleerMotion.loaderDelay)));
    expect(tester.getSize(find.byType(CleerLoader)), const Size.square(40));
    Finder ring() => find.descendant(of: find.byType(CleerLoader), matching: find.byType(CustomPaint));
    expect(ring(), findsNothing, reason: 'a fast answer never flashes a loader');
    await tester.pump(const Duration(milliseconds: 299));
    expect(ring(), findsNothing);
    await tester.pump(const Duration(milliseconds: 2));
    expect(ring(), findsOneWidget);
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pumpWidget(_app(const CleerLoader(key: ValueKey('still')), lessMotion: true));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('the debug page shows every part and walks every state', (tester) async {
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: UiLocalizations.localizationsDelegates,
        supportedLocales: UiLocalizations.supportedLocales,
        home: const CleerMotionGallery(),
      ),
    );
    expect(find.byType(CleerMorph), findsNWidgets(3));
    expect(find.byType(CleerBadge), findsNWidgets(5));
    expect(find.byType(CleerLoader), findsNWidgets(4));
    for (final s in ['checking', 'failed', 'checking', 'done', 'idle']) {
      await tester.tap(find.byKey(ValueKey('motion-state-$s')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pump(const Duration(milliseconds: 1000));
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.byKey(const ValueKey('motion-pop')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });
}
