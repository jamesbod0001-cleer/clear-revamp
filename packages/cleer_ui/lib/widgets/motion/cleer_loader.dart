import 'dart:async';

import 'package:cleer_ui/l10n/generated/ui_localizations.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/themes/tokens/cleer_motion.dart';
import 'package:cleer_ui/widgets/motion/cleer_morph_painter.dart';
import 'package:flutter/widgets.dart';

/// The two sizes a loader comes in.
enum CleerLoaderSize {
  /// 20 px: inside a button or a row.
  small(20),

  /// 40 px: a page or a sheet that is loading.
  large(40);

  const CleerLoaderSize(this.px);
  final double px;
}

/// Cleer's loader: a small ring of six petals that turns once every 1.6 seconds.
///
/// It shows after [delay], so a fast answer never flashes it, and slows down once a wait passes 8 seconds. Its ticker
/// stops while it is hidden (a covered page, a closed tab). With less motion on, the ring shows but stays still.
class CleerLoader extends StatefulWidget {
  const CleerLoader({
    super.key,
    this.size = CleerLoaderSize.large,
    this.delay = Duration.zero,
    this.color,
    this.semanticLabel,
  });

  /// The 20 px loader, for a busy button.
  const CleerLoader.small({super.key, this.delay = Duration.zero, this.color, this.semanticLabel})
    : size = CleerLoaderSize.small;

  final CleerLoaderSize size;

  /// How long to wait before showing. Full-page loaders pass [CleerMotion.loaderDelay].
  final Duration delay;

  /// One colour for every petal, for a loader on a filled button. Left out, the petals run from brandDeep to
  /// primaryBlue.
  final Color? color;

  /// What a screen reader says. Left out, the package's "Loading".
  final String? semanticLabel;

  @override
  State<CleerLoader> createState() => _CleerLoaderState();
}

class _CleerLoaderState extends State<CleerLoader> with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(vsync: this, duration: CleerMotion.ringTurn);
  Timer? _show;
  Timer? _slow;
  late bool _visible = widget.delay == Duration.zero;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    if (!_visible) {
      _show = Timer(widget.delay, () {
        if (!mounted) return;
        setState(() => _visible = true);
        _sync();
      });
    }
    _slow = Timer(CleerMotion.slowAfter, () {
      if (!mounted) return;
      _turn.duration = CleerMotion.ringTurnSlow;
      if (!_turn.isAnimating) return;
      // Carry on from where the ring is, at half the speed.
      _turn.forward(from: _turn.value).then((_) {
        if (mounted && _visible && !_reduced) _turn.repeat();
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    _sync();
  }

  /// Turns only while it can be seen and motion is allowed.
  void _sync() {
    final spin = _visible && !_reduced;
    if (spin && !_turn.isAnimating) {
      _turn.repeat();
    } else if (!spin && _turn.isAnimating) {
      _turn.stop();
    }
  }

  @override
  void dispose() {
    _show?.cancel();
    _slow?.cancel();
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final px = widget.size.px;
    const one = AlwaysStoppedAnimation<double>(1);
    const zero = AlwaysStoppedAnimation<double>(0);
    final label = widget.semanticLabel ?? UiLocalizations.of(context)?.motionLoading;
    return Semantics(
      label: _visible ? label : null,
      liveRegion: _visible,
      child: SizedBox.square(
        dimension: px,
        child: !_visible
            ? null
            : RepaintBoundary(
                child: CustomPaint(
                  size: Size.square(px),
                  painter: CleerMorphPainter(
                    form: one,
                    turn: _turn,
                    merge: zero,
                    mark: zero,
                    ringSize: px,
                    petalStart: widget.color ?? AppColors.brandDeep,
                    petalEnd: widget.color ?? AppColors.primaryBlue,
                    badgeColor: AppColors.success,
                    markColor: AppColors.white,
                    markKind: CleerBadgeMark.none,
                  ),
                ),
              ),
      ),
    );
  }
}
