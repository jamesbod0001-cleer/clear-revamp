import 'dart:async';
import 'dart:math' as math;

import 'package:cleer_ui/l10n/generated/ui_localizations.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/themes/tokens/cleer_motion.dart';
import 'package:cleer_ui/widgets/motion/cleer_morph_painter.dart';
import 'package:flutter/widgets.dart';

/// Where a check stands. The screen sets this from what the server said, never from a tap or a timer.
///
/// - [idle]: nothing is being checked; the [CleerMorph.child] shows.
/// - [checking]: the request has been sent and no answer has come yet.
/// - [failed]: the answer was no, or there was no answer. The ring opens back into what was there before.
/// - [done]: the server confirmed it. The petals merge into the badge.
enum CleerMorphState { idle, checking, failed, done }

/// What the petals grow out of.
enum CleerMorphOrigin {
  /// A centred row of six code boxes, which fill with colour and curl into the ring.
  boxes,

  /// Nothing: the petals bloom from the centre.
  centre,
}

/// Cleer's morph: petals form a ring, the ring turns while the server checks, and on success the petals merge into a
/// scalloped badge and a white tick draws itself. On failure the ring opens back into what was there before.
///
/// The widget only draws [state]. It never decides an outcome, never delays a request, and plays success once: a
/// widget first built already [CleerMorphState.done] shows the still badge.
class CleerMorph extends StatefulWidget {
  const CleerMorph({
    super.key,
    required this.state,
    this.child,
    this.origin = CleerMorphOrigin.centre,
    this.size = 64,
    this.mark = CleerBadgeMark.tick,
    this.boxSize = const Size(60, 60),
    this.boxGap = 8,
    this.boxRadius = 10,
    this.checkingLabel,
    this.failedLabel,
    this.doneLabel,
    this.onFailedSettled,
  });

  final CleerMorphState state;

  /// What is there when nothing is being checked: the code boxes, a button, a form. It fades out as the ring forms
  /// and is back, untouched, after a failure. It stays in the tree throughout, so what was typed is kept.
  final Widget? child;

  final CleerMorphOrigin origin;

  /// The ring's and the badge's width.
  final double size;

  final CleerBadgeMark mark;

  /// The code boxes' size, gap and corner, for [CleerMorphOrigin.boxes]. They must match the boxes in [child].
  final Size boxSize;
  final double boxGap;
  final double boxRadius;

  /// What a screen reader is told in each state. The package's own words are used when these are left out.
  final String? checkingLabel;
  final String? failedLabel;
  final String? doneLabel;

  /// Called once the ring has finished opening back after a failure.
  final VoidCallback? onFailedSettled;

  @override
  State<CleerMorph> createState() => _CleerMorphState();
}

class _CleerMorphState extends State<CleerMorph> with TickerProviderStateMixin {
  late final AnimationController _form = AnimationController(vsync: this, duration: CleerMotion.ringForm);
  late final AnimationController _turn = AnimationController(vsync: this, duration: CleerMotion.ringTurn);
  late final AnimationController _merge = AnimationController(vsync: this, duration: CleerMotion.badgeMerge);
  late final AnimationController _mark = AnimationController(vsync: this, duration: CleerMotion.tickDraw);

  late final Animation<double> _mergeCurve = CurvedAnimation(parent: _merge, curve: CleerMotion.badgeMergeCurve);
  late final Animation<double> _markCurve = CurvedAnimation(parent: _mark, curve: CleerMotion.tickCurve);

  /// The child is gone by the time the petals have left their start.
  late final Animation<double> _childOpacity = Tween<double>(
    begin: 1,
    end: 0,
  ).animate(CurvedAnimation(parent: _form, curve: const Interval(0, 0.15)));

  Timer? _slow;
  bool _reduced = false;
  bool _entered = false;

  /// Bumped on every state change, so a step waiting on an earlier animation knows it is out of date.
  int _run = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final changed = reduced != _reduced;
    _reduced = reduced;
    if (!_entered) {
      _entered = true;
      _enter(widget.state, first: true);
    } else if (changed) {
      // Less motion was switched on or off part-way: settle on the still picture of the current state.
      _enter(widget.state, first: true);
    }
  }

  @override
  void didUpdateWidget(CleerMorph old) {
    super.didUpdateWidget(old);
    if (old.state != widget.state) _enter(widget.state, first: false);
  }

  void _stopAll() {
    _slow?.cancel();
    _slow = null;
    _form.stop();
    _turn.stop();
    _merge.stop();
    _mark.stop();
  }

  /// Moves to [state]. [first] is the first build (or a change of the less-motion setting): it shows the still
  /// picture of that state and plays nothing, so reopening something finished never replays success.
  void _enter(CleerMorphState state, {required bool first}) {
    final run = ++_run;
    _stopAll();
    switch (state) {
      case CleerMorphState.idle:
        _form.value = 0;
        _turn.value = 0;
        _merge.value = 0;
        _mark.value = 0;
      case CleerMorphState.checking:
        _merge.value = 0;
        _mark.value = 0;
        if (_reduced) {
          _form.value = 1;
          _turn.value = 0;
          return;
        }
        _slow = Timer(CleerMotion.slowAfter, () {
          if (!mounted || run != _run) return;
          if (!_turn.isAnimating) return;
          // Carry on from where the ring is, at half the speed: no jump back to the top.
          _turn.duration = CleerMotion.ringTurnSlow;
          _turn.forward(from: _turn.value).then((_) {
            if (!mounted || run != _run) return;
            _turn.repeat();
          });
        });
        _turn.duration = CleerMotion.ringTurn;
        _form.forward().then((_) {
          if (!mounted || run != _run) return;
          _turn.repeat();
        });
      case CleerMorphState.failed:
        _merge.value = 0;
        _mark.value = 0;
        if (_reduced || first) {
          _form.value = 0;
          _turn.value = 0;
          if (!first) widget.onFailedSettled?.call();
          return;
        }
        _form.reverse().then((_) {
          if (!mounted || run != _run) return;
          _turn.value = 0;
          widget.onFailedSettled?.call();
        });
      case CleerMorphState.done:
        if (_reduced || first) {
          _form.value = 1;
          _merge.value = 1;
          _mark.value = 1;
          return;
        }
        _finish(run);
    }
  }

  /// The petals close into the badge where they are, then the mark draws. An answer that comes before the ring has
  /// finished forming is not held back: the ring closes up quickly first.
  Future<void> _finish(int run) async {
    if (_form.value < 1) {
      await _form.animateTo(1, duration: CleerMotion.quick);
      if (!mounted || run != _run) return;
    }
    await _merge.forward(from: 0);
    if (!mounted || run != _run) return;
    await _mark.forward(from: 0);
  }

  @override
  void dispose() {
    _slow?.cancel();
    _form.dispose();
    _turn.dispose();
    _merge.dispose();
    _mark.dispose();
    super.dispose();
  }

  String? _label(BuildContext context) {
    final l10n = UiLocalizations.of(context);
    return switch (widget.state) {
      CleerMorphState.idle => null,
      CleerMorphState.checking => widget.checkingLabel ?? l10n?.motionChecking,
      CleerMorphState.failed => widget.failedLabel ?? l10n?.motionFailed,
      CleerMorphState.done => widget.doneLabel ?? l10n?.motionDone,
    };
  }

  CleerMorphPainter _painter({
    required Animation<double> form,
    required Animation<double> turn,
    required Animation<double> merge,
    required Animation<double> mark,
  }) => CleerMorphPainter(
    form: form,
    turn: turn,
    merge: merge,
    mark: mark,
    ringSize: widget.size,
    petalStart: AppColors.brandDeep,
    petalEnd: AppColors.primaryBlue,
    badgeColor: AppColors.success,
    markColor: AppColors.white,
    markKind: widget.mark,
    boxSize: widget.origin == CleerMorphOrigin.boxes ? widget.boxSize : null,
    boxGap: widget.boxGap,
    boxRadius: widget.boxRadius,
  );

  Size get _canvas {
    if (widget.origin == CleerMorphOrigin.centre) return Size.square(widget.size);
    const n = CleerMotion.petals;
    return Size(
      n * widget.boxSize.width + (n - 1) * widget.boxGap,
      math.max(widget.boxSize.height, widget.size),
    );
  }

  @override
  Widget build(BuildContext context) {
    final label = _label(context);
    final busy = widget.state == CleerMorphState.checking || widget.state == CleerMorphState.done;
    final child = widget.child;

    final Widget picture;
    if (_reduced) {
      // Less motion: no spin, curl or slide. The still ring or badge cross-fades with what was there.
      const one = AlwaysStoppedAnimation<double>(1);
      const zero = AlwaysStoppedAnimation<double>(0);
      final Widget still = switch (widget.state) {
        CleerMorphState.checking => CustomPaint(
          key: const ValueKey('cleer-morph-ring'),
          size: _canvas,
          painter: _painter(form: one, turn: zero, merge: zero, mark: zero),
        ),
        CleerMorphState.done => CustomPaint(
          key: const ValueKey('cleer-morph-badge'),
          size: _canvas,
          painter: _painter(form: one, turn: zero, merge: one, mark: one),
        ),
        _ => KeyedSubtree(key: const ValueKey('cleer-morph-child'), child: child ?? SizedBox.fromSize(size: _canvas)),
      };
      picture = Stack(
        alignment: Alignment.center,
        children: [
          // Kept in the tree (and its state with it) while the still picture is over it.
          if (child != null && busy) Visibility.maintain(visible: false, child: child),
          AnimatedSwitcher(duration: CleerMotion.reduced, child: still),
        ],
      );
    } else {
      picture = Stack(
        alignment: Alignment.center,
        children: [
          if (child != null) FadeTransition(opacity: _childOpacity, child: child),
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                size: _canvas,
                painter: _painter(form: _form, turn: _turn, merge: _mergeCurve, mark: _markCurve),
              ),
            ),
          ),
        ],
      );
    }

    return Semantics(
      container: true,
      // The state is announced by itself; what is under the ring keeps its own labels.
      explicitChildNodes: true,
      liveRegion: label != null,
      label: label,
      // Nothing under the ring can be tapped while a check is running or once it is done.
      child: AbsorbPointer(absorbing: busy, child: picture),
    );
  }
}
