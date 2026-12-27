import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cleer/ui/core/art/art_sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Where an illustration is in its story, handed to every layer when it paints.
class IllustrationFrame {
  const IllustrationFrame({required this.progress, required this.drift, this.sheet});

  /// 0 is nothing drawn yet, 1 is the finished drawing.
  final double progress;

  /// The gentle float once the drawing is finished: -1 to 1, 0 when still.
  final double drift;

  /// The picture sheet the pieces are cut from.
  final ui.Image? sheet;

  /// How far a piece is through its own part of the story: 0 before [from], 1 after [to], shaped by [curve] between.
  /// A curve that overshoots (easeOutBack) gives values a little past 1 on the way.
  double span(double from, double to, [Curve curve = Curves.linear]) {
    final t = ((progress - from) / (to - from)).clamp(0.0, 1.0).toDouble();
    return curve.transform(t);
  }
}

/// One piece of an illustration, drawn in a 300 by 300 box with (0, 0) at the top left.
class IllustrationLayer {
  const IllustrationLayer({
    required this.name,
    required this.paint,
    this.floats = true,
    this.pivot = const Offset(150, 230),
    this.foldAfter = 0,
    this.foldBy = const Offset(0, 26),
    this.foldTurn = 0,
  });

  /// What the piece is, for whoever reads the code: "door", "notes".
  final String name;

  final void Function(Canvas canvas, IllustrationFrame frame) paint;

  /// Whether the piece rides the gentle float. A shadow on the ground does not.
  final bool floats;

  /// How the piece leaves as the next slide opens: it shrinks into [pivot], moving [foldBy] and turning [foldTurn], and
  /// starts [foldAfter] (0 to 0.4) of the way through the swipe. Pieces that belong together share the same values.
  final Offset pivot;
  final double foldAfter;
  final Offset foldBy;
  final double foldTurn;
}

/// Draws an illustration from separate [layers], at any point of its story.
///
/// [progress] runs from 0 to 1, and [fold] from 0 (whole) to 1 (folded away). The widget owns no animation: it only
/// paints, with one painter in its own repaint boundary, so a frame costs one small paint and no rebuild.
///
/// The drawing is decoration: it is hidden from screen readers, and the words beside it speak.
class LayeredIllustration extends StatelessWidget {
  const LayeredIllustration({
    super.key,
    required this.layers,
    required this.progress,
    this.sheet,
    this.drift = const AlwaysStoppedAnimation<double>(0),
    this.fold = const AlwaysStoppedAnimation<double>(0),
    this.grow = const AlwaysStoppedAnimation<double>(1),
    this.lag = const AlwaysStoppedAnimation<double>(0),
    this.floatDistance = 4,
  });

  /// The side of the square every layer draws in.
  static const double box = 300;

  final List<IllustrationLayer> layers;
  final ui.Image? sheet;
  final Animation<double> progress;

  /// -1 to 1; floating layers move up and down by [floatDistance] with it.
  final Animation<double> drift;
  final Animation<double> fold;

  /// The size of the whole drawing as its slide first comes in, from 0 to 1.
  final Animation<double> grow;

  /// How far the drawing hangs back from its moving slide, in its own widths, so that one folds up near the middle of
  /// the screen as the next grows there.
  final Animation<double> lag;
  final double floatDistance;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _IllustrationPainter(layers, sheet, progress, drift, fold, grow, lag, floatDistance),
        ),
      ),
    );
  }
}

class _IllustrationPainter extends CustomPainter {
  _IllustrationPainter(this.layers, this.sheet, this.progress, this.drift, this.fold, this.grow, this.lag, this.floatDistance)
    : super(repaint: Listenable.merge(<Listenable>[progress, drift, fold, grow, lag]));

  final List<IllustrationLayer> layers;
  final ui.Image? sheet;
  final Animation<double> progress;
  final Animation<double> drift;
  final Animation<double> fold;
  final Animation<double> grow;
  final Animation<double> lag;
  final double floatDistance;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final frame = IllustrationFrame(progress: progress.value.clamp(0.0, 1.0).toDouble(), drift: drift.value, sheet: sheet);
    final folded = fold.value.clamp(0.0, 1.0).toDouble();
    if (frame.progress <= 0 || folded >= 1) return;
    const box = LayeredIllustration.box;
    final scale = math.min(size.width, size.height) / box;
    canvas
      ..save()
      ..translate((size.width - box * scale) / 2 + lag.value * size.width, (size.height - box * scale) / 2)
      ..scale(scale);
    final grown = grow.value.clamp(0.0, 1.0).toDouble();
    if (grown < 1) {
      canvas
        ..translate(box / 2, box * 0.7)
        ..scale(ui.lerpDouble(0.3, 1, grown)!)
        ..translate(-box / 2, -box * 0.7);
    }
    for (final layer in layers) {
      canvas.save();
      if (layer.floats && frame.drift != 0) canvas.translate(0, frame.drift * floatDistance);
      if (folded > 0) {
        // Every piece is gone by 0.85 of the swipe, so the next drawing has the stage.
        final t = ((folded - layer.foldAfter * 0.6) / (0.85 - layer.foldAfter * 0.6)).clamp(0.0, 1.0).toDouble();
        final left = 1 - Curves.easeInOutQuad.transform(t);
        if (left <= 0.01) {
          canvas.restore();
          continue;
        }
        canvas
          ..translate(layer.pivot.dx + layer.foldBy.dx * t, layer.pivot.dy + layer.foldBy.dy * t)
          ..rotate(layer.foldTurn * t)
          ..scale(left)
          ..translate(-layer.pivot.dx, -layer.pivot.dy);
      }
      layer.paint(canvas, frame);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_IllustrationPainter old) =>
      old.layers != layers ||
      old.sheet != sheet ||
      old.progress != progress ||
      old.drift != drift ||
      old.fold != fold ||
      old.grow != grow ||
      old.lag != lag ||
      old.floatDistance != floatDistance;
}

/// Plays a [LayeredIllustration]: the pieces arrive over [buildDuration], then the drawing floats very gently for as
/// long as it is [active].
///
/// - While it is not [active] (its slide is off screen) nothing runs. It carries on from where it was when it is
///   active again.
/// - With a [page], it follows the finger: the first time its slide comes in, the first pieces build with the swipe, and
///   the rest plays once the slide has settled. Whenever its slide goes out it folds away, and unfolds coming back.
/// - With the phone's "reduce motion" setting on, it shows the finished drawing and never moves.
/// - It never blocks a touch: it is paint only.
class AnimatedIllustration extends StatefulWidget {
  const AnimatedIllustration({
    super.key,
    required this.layers,
    required this.asset,
    this.active = true,
    this.page,
    this.index = 0,
    this.buildDuration = const Duration(milliseconds: 1900),
    this.floatPeriod = const Duration(milliseconds: 3200),
  });

  final List<IllustrationLayer> layers;

  /// The picture sheet the layers are cut from.
  final String asset;

  /// True while the illustration can be seen.
  final bool active;

  /// Where the slides are, in pages (0.5 is halfway from the first to the second), and which page this one is.
  final ValueListenable<double>? page;
  final int index;

  final Duration buildDuration;

  /// One full rise and fall of the float.
  final Duration floatPeriod;

  /// How much of the story a swipe builds before the slide has settled.
  static const double swipeShare = 0.16;

  @override
  State<AnimatedIllustration> createState() => _AnimatedIllustrationState();
}

class _AnimatedIllustrationState extends State<AnimatedIllustration>
    with TickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  late final AnimationController _build = AnimationController(vsync: this, duration: widget.buildDuration)
    ..addStatusListener(_onBuildStatus);
  late final AnimationController _float = AnimationController(vsync: this, duration: widget.floatPeriod);
  late final Animation<double> _drift = _float.drive(const _Sine());
  late Listenable _moves;
  late Animation<double> _progress;
  late Animation<double> _fold;
  late Animation<double> _grow;
  late Animation<double> _lag;

  bool _reduced = false;
  bool _ready = false;

  /// Slides stay alive off screen, so a drawing that has played is still finished when its slide comes back.
  @override
  bool get wantKeepAlive => widget.page != null;

  /// How far this slide is from the middle of the screen, in pages.
  double get _off => widget.page == null ? 0 : (widget.page!.value - widget.index).abs().clamp(0.0, 1.0).toDouble();

  void _listen() {
    _moves = Listenable.merge(<Listenable?>[_build, widget.page]);
    _progress = _Derived(_moves, () {
      if (_reduced) return 1;
      if (_build.value > 0) return _build.value;
      return widget.page == null ? 0 : AnimatedIllustration.swipeShare * (1 - _off) * (_off == 0 ? 0 : 1);
    });
    _fold = _Derived(_moves, () => _reduced || _build.value == 0 ? 0 : _off);
    _grow = _Derived(_moves, () => _reduced || _build.value > 0 ? 1 : 1 - _off);
    _lag = _Derived(_moves, () => _reduced || widget.page == null ? 0 : (widget.page!.value - widget.index).clamp(-1.0, 1.0).toDouble() * (_build.value == 0 ? 0.25 : 0.7));
  }

  void _onBuildStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _sync();
  }

  void _onPage() {
    // The slide has just come to rest: go on from what the swipe has already built.
    if (_ready && widget.active && _build.value == 0 && !_build.isAnimating && _off > 0 && _off < 0.02) {
      _build.value = AnimatedIllustration.swipeShare * (1 - _off);
    }
    _sync();
  }

  @override
  void initState() {
    super.initState();
    _listen();
    widget.page?.addListener(_onPage);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    _sync();
  }

  @override
  void didUpdateWidget(AnimatedIllustration old) {
    super.didUpdateWidget(old);
    _build.duration = widget.buildDuration;
    _float.duration = widget.floatPeriod;
    if (old.page != widget.page || old.index != widget.index) {
      old.page?.removeListener(_onPage);
      widget.page?.addListener(_onPage);
      _listen();
      updateKeepAlive();
    }
    if (old.active != widget.active) _sync();
  }

  /// Runs what should be running, and nothing else.
  void _sync() {
    if (_reduced) {
      _build
        ..stop()
        ..value = 1;
      _float
        ..stop()
        ..value = 0;
      return;
    }
    if (!widget.active || !_ready || _off > 0.02) {
      _build.stop();
      _float.stop();
      return;
    }
    if (!_build.isCompleted) {
      if (!_build.isAnimating) _build.forward();
    } else if (!_float.isAnimating) {
      _float.repeat();
    }
  }

  @override
  void dispose() {
    widget.page?.removeListener(_onPage);
    _build.dispose();
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ArtSheet(
      asset: widget.asset,
      builder: (context, sheet) {
        if (sheet != null && !_ready) {
          _ready = true;
          // The story starts once its pieces are loaded, so nothing pops in halfway through.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _sync();
          });
        }
        return LayeredIllustration(layers: widget.layers, sheet: sheet, progress: _progress, drift: _drift, fold: _fold, grow: _grow, lag: _lag);
      },
    );
  }
}

/// A value worked out from others, for a painter to listen to.
class _Derived extends Animation<double> {
  _Derived(this._source, this._read);
  final Listenable _source;
  final double Function() _read;

  @override
  double get value => _read();
  @override
  AnimationStatus get status => AnimationStatus.forward;
  @override
  void addListener(VoidCallback listener) => _source.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => _source.removeListener(listener);
  @override
  void addStatusListener(AnimationStatusListener listener) {}
  @override
  void removeStatusListener(AnimationStatusListener listener) {}
}

/// One smooth rise and fall per turn of the controller, starting and ending at rest in the middle.
class _Sine extends Animatable<double> {
  const _Sine();

  @override
  double transform(double t) => math.sin(2 * math.pi * t);
}
