import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/themes/tokens/cleer_motion.dart';
import 'package:cleer_ui/widgets/motion/cleer_morph_painter.dart';
import 'package:flutter/widgets.dart';

/// The scalloped badge the morph ends on, by itself: with a tick, a shield, or plain.
///
/// It is still by default, which is what a finished deal shows when it is opened again. With [pop] it pops in once
/// when it first appears (a "done" screen), with no ring before it. Show it only for something the server has
/// confirmed.
class CleerBadge extends StatefulWidget {
  const CleerBadge({
    super.key,
    this.size = 64,
    this.mark = CleerBadgeMark.tick,
    this.pop = false,
    this.semanticLabel,
  });

  final double size;
  final CleerBadgeMark mark;

  /// Pop in once, on first build. Never replays on rebuild.
  final bool pop;

  /// What a screen reader says for the badge. Left out, the badge is decoration and the text beside it speaks.
  final String? semanticLabel;

  @override
  State<CleerBadge> createState() => _CleerBadgeState();
}

class _CleerBadgeState extends State<CleerBadge> with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(vsync: this, duration: CleerMotion.badgePop);
  bool _started = false;
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (_started) return;
    _started = true;
    if (!widget.pop) {
      _pop.value = 1;
    } else {
      // Less motion: the same 250 ms would be a scale, so it becomes a short fade instead.
      if (_reduced) _pop.duration = CleerMotion.reduced;
      _pop.forward();
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const one = AlwaysStoppedAnimation<double>(1);
    const zero = AlwaysStoppedAnimation<double>(0);
    final Widget badge = RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: CleerMorphPainter(
          form: one,
          turn: zero,
          merge: one,
          mark: one,
          ringSize: widget.size,
          petalStart: AppColors.success,
          petalEnd: AppColors.success,
          badgeColor: AppColors.success,
          markColor: AppColors.white,
          markKind: widget.mark,
        ),
      ),
    );
    final Widget shown = !widget.pop
        ? badge
        : _reduced
        ? FadeTransition(opacity: _pop, child: badge)
        : ScaleTransition(
            scale: CurvedAnimation(parent: _pop, curve: CleerMotion.badgePopCurve),
            child: badge,
          );
    final label = widget.semanticLabel;
    return label == null ? ExcludeSemantics(child: shown) : Semantics(label: label, image: true, child: shown);
  }
}
