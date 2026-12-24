// Films the shared motion parts frame by frame (25 a second) so the morph can be watched without a phone:
// the frames land in build/shots as motion_<scene>_<nnn>.png, and the Screens job saves them with the other pictures.
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

const _frame = Duration(milliseconds: 40);
const _boxSize = Size(44, 52);

class _Stage extends StatelessWidget {
  const _Stage({required this.state, this.boxes = false, this.mark = CleerBadgeMark.tick, required this.caption});
  final CleerMorphState state;
  final bool boxes;
  final CleerBadgeMark mark;
  final String caption;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CleerMorph(
              state: state,
              origin: boxes ? CleerMorphOrigin.boxes : CleerMorphOrigin.centre,
              boxSize: _boxSize,
              mark: mark,
              size: 72,
              child: boxes
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        for (final d in '482915'.split(''))
                          Container(
                            width: _boxSize.width,
                            height: _boxSize.height,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              border: Border.all(color: AppColors.outline, width: 1.5),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(d, style: Theme.of(context).textTheme.titleLarge),
                          ),
                      ],
                    )
                  : const SizedBox.square(dimension: 72),
            ),
            const SizedBox(height: 28),
            Text(caption, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

void main() {
  /// Plays [steps] (a state, a caption, and how long to stay in it) and snaps a frame every 40 ms.
  Future<void> film(
    WidgetTester tester,
    String scene,
    List<(CleerMorphState, String, int)> steps, {
    bool boxes = false,
    CleerBadgeMark mark = CleerBadgeMark.tick,
  }) async {
    final state = ValueNotifier<(CleerMorphState, String)>((steps.first.$1, steps.first.$2));
    addTearDown(state.dispose);
    await pumpScreen(
      tester,
      ValueListenableBuilder(
        valueListenable: state,
        builder: (_, s, _) => _Stage(state: s.$1, caption: s.$2, boxes: boxes, mark: mark),
      ),
      size: const Size(360, 240),
    );
    var n = 0;
    for (final (s, caption, ms) in steps) {
      state.value = (s, caption);
      await tester.pump();
      for (var t = 0; t < ms; t += _frame.inMilliseconds) {
        await snap(tester, 'motion_${scene}_${(n++).toString().padLeft(3, '0')}');
        await tester.pump(_frame);
      }
    }
    expect(tester.takeException(), isNull);
  }

  testWidgets('code boxes curl into the ring, the server says yes, the badge and tick', (tester) async {
    await film(tester, 'a_code_ok', boxes: true, [
      (CleerMorphState.idle, 'Six digits typed', 400),
      (CleerMorphState.checking, 'Checking with the server', 2600),
      (CleerMorphState.done, 'Server confirmed', 1500),
    ]);
  });

  testWidgets('code boxes curl into the ring, the server says no, the ring opens back', (tester) async {
    await film(tester, 'b_code_wrong', boxes: true, [
      (CleerMorphState.idle, 'Six digits typed', 400),
      (CleerMorphState.checking, 'Checking with the server', 2000),
      (CleerMorphState.failed, 'Not accepted: back to the boxes', 1400),
    ]);
  });

  testWidgets('the ring blooms from the centre and ends on the shield', (tester) async {
    await film(tester, 'c_shield', mark: CleerBadgeMark.shield, [
      (CleerMorphState.idle, 'Payment sent', 200),
      (CleerMorphState.checking, 'Waiting for confirmation', 2400),
      (CleerMorphState.done, 'Server status: paid', 1500),
    ]);
  });

  testWidgets('the loaders, and the debug page', (tester) async {
    await pumpScreen(
      tester,
      const Scaffold(
        backgroundColor: AppColors.white,
        body: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 32,
            children: [CleerLoader.small(), CleerLoader(), CleerBadge(), CleerBadge(mark: CleerBadgeMark.shield)],
          ),
        ),
      ),
      size: const Size(360, 240),
    );
    for (var n = 0; n < 40; n++) {
      await snap(tester, 'motion_d_loader_${n.toString().padLeft(3, '0')}');
      await tester.pump(_frame);
    }
    await pumpScreen(tester, const CleerMotionGallery(), size: const Size(390, 1100));
    await tester.tap(find.byKey(const ValueKey('motion-state-checking')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1300));
    await snap(tester, 'motion_gallery_checking');
    await tester.tap(find.byKey(const ValueKey('motion-state-done')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 300));
    await snap(tester, 'motion_gallery_done');
    expect(tester.takeException(), isNull);
  });
}
