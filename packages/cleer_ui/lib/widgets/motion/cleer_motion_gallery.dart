import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/themes/tokens/cleer_motion.dart';
import 'package:cleer_ui/widgets/motion/cleer_badge.dart';
import 'package:cleer_ui/widgets/motion/cleer_loader.dart';
import 'package:cleer_ui/widgets/motion/cleer_morph.dart';
import 'package:cleer_ui/widgets/motion/cleer_morph_painter.dart';
import 'package:flutter/material.dart';

/// A debug-only page that shows every motion part in every state. The app opens it at /debug/motion in debug builds
/// only; no customer ever sees it, so its labels are plain English and not in the localization files.
class CleerMotionGallery extends StatefulWidget {
  const CleerMotionGallery({super.key});

  /// The size of the stand-in code boxes on this page.
  static const Size boxSize = Size(44, 52);

  @override
  State<CleerMotionGallery> createState() => _CleerMotionGalleryState();
}

class _CleerMotionGalleryState extends State<CleerMotionGallery> {
  CleerMorphState _state = CleerMorphState.idle;
  int _popRun = 0;

  Widget _boxes() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < CleerMotion.petals; i++) ...[
        if (i > 0) const SizedBox(width: 8),
        Container(
          width: CleerMotionGallery.boxSize.width,
          height: CleerMotionGallery.boxSize.height,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.white,
            border: Border.all(color: AppColors.outline),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text('${i + 1}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
        ),
      ],
    ],
  );

  Widget _section(String title, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: 28),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        const SizedBox(height: 12),
        Center(child: child),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Motion parts')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final s in CleerMorphState.values)
                ChoiceChip(
                  key: ValueKey('motion-state-${s.name}'),
                  label: Text(s.name),
                  selected: _state == s,
                  onSelected: (_) => setState(() => _state = s),
                ),
            ],
          ),
          const SizedBox(height: 24),
          _section(
            'CleerMorph from the code boxes',
            CleerMorph(
              state: _state,
              origin: CleerMorphOrigin.boxes,
              boxSize: CleerMotionGallery.boxSize,
              child: _boxes(),
            ),
          ),
          _section('CleerMorph from the centre, tick', CleerMorph(state: _state)),
          _section('CleerMorph from the centre, shield', CleerMorph(state: _state, mark: CleerBadgeMark.shield)),
          _section(
            'CleerBadge: tick, shield, plain (still)',
            const Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 20,
              children: [
                CleerBadge(),
                CleerBadge(mark: CleerBadgeMark.shield),
                CleerBadge(mark: CleerBadgeMark.none),
                CleerBadge(size: 96),
              ],
            ),
          ),
          _section(
            'CleerBadge pop (tap to play again)',
            GestureDetector(
              key: const ValueKey('motion-pop'),
              onTap: () => setState(() => _popRun++),
              child: CleerBadge(key: ValueKey(_popRun), pop: true),
            ),
          ),
          _section(
            'CleerLoader: 20 px, 40 px, one colour, after 300 ms',
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 24,
              children: [
                const CleerLoader.small(),
                const CleerLoader(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                  decoration: BoxDecoration(color: AppColors.brandDeep, borderRadius: BorderRadius.circular(12)),
                  child: const CleerLoader.small(color: AppColors.white),
                ),
                const CleerLoader(delay: CleerMotion.loaderDelay),
              ],
            ),
          ),
          _section(
            'CleerMotion',
            const Text(
              'quick 100 ms · standard 200 ms · sheet 250 in, 200 out\n'
              'petal 700 ms, 40 ms apart · turn 1.6 s, 3.2 s after 8 s\n'
              'merge 450 ms · tick 250 ms · pop 250 ms · less motion 150 ms fade',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, height: 1.5, color: AppColors.grey1000),
            ),
          ),
        ],
      ),
    );
  }
}
