import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Where an illustration is in its story, handed to every layer when it paints.
class IllustrationFrame {
  const IllustrationFrame({required this.progress, required this.drift});

  /// 0 is nothing drawn yet, 1 is the finished drawing.
  final double progress;

  /// The gentle float once the drawing is finished: -1 to 1, 0 when still.
  final double drift;

  /// How far a piece is through its own part of the story: 0 before [from], 1 after [to], shaped by [curve] between.
  /// A curve that overshoots (easeOutBack) gives values a little past 1 on the way.
  double span(double from, double to, [Curve curve = Curves.linear]) {
    final t = ((progress - from) / (to - from)).clamp(0.0, 1.0).toDouble();
    return curve.transform(t);
  }
}

/// One piece of an illustration, drawn in a 300 by 300 box with (0, 0) at the top left.
class IllustrationLayer {
  const IllustrationLayer({required this.name, required this.paint, this.floats = true});

  /// What the piece is, for whoever reads the code: "door", "notes".
  final String name;

  final void Function(Canvas canvas, IllustrationFrame frame) paint;

  /// Whether the piece rides the gentle float. A shadow on the ground does not.
  final bool floats;
}

/// Draws an illustration from separate [layers], at any point of its story.
///
/// [progress] runs from 0 to 1. Hand it a controller to play the story, a scroll-linked animation to scrub it with
/// the finger, or `AlwaysStoppedAnimation(1)` for the finished drawing. The widget owns no animation: it only paints,
/// with one painter in its own repaint boundary, so a frame costs one small paint and no rebuild.
///
/// The drawing is decoration: it is hidden from screen readers, and the words beside it speak.
class LayeredIllustration extends StatelessWidget {
  const LayeredIllustration({
    super.key,
    required this.layers,
    required this.progress,
    this.drift = const AlwaysStoppedAnimation<double>(0),
    this.floatDistance = 4,
  });

  /// The side of the square every layer draws in.
  static const double box = 300;

  final List<IllustrationLayer> layers;
  final Animation<double> progress;

  /// -1 to 1; floating layers move up and down by [floatDistance] with it.
  final Animation<double> drift;
  final double floatDistance;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _IllustrationPainter(layers, progress, drift, floatDistance),
        ),
      ),
    );
  }
}

class _IllustrationPainter extends CustomPainter {
  _IllustrationPainter(this.layers, this.progress, this.drift, this.floatDistance)
    : super(repaint: Listenable.merge(<Listenable>[progress, drift]));

  final List<IllustrationLayer> layers;
  final Animation<double> progress;
  final Animation<double> drift;
  final double floatDistance;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final frame = IllustrationFrame(progress: progress.value.clamp(0.0, 1.0).toDouble(), drift: drift.value);
    if (frame.progress <= 0) return;
    const box = LayeredIllustration.box;
    final scale = math.min(size.width, size.height) / box;
    canvas
      ..save()
      ..translate((size.width - box * scale) / 2, (size.height - box * scale) / 2)
      ..scale(scale);
    for (final layer in layers) {
      canvas.save();
      if (layer.floats && frame.drift != 0) canvas.translate(0, frame.drift * floatDistance);
      layer.paint(canvas, frame);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_IllustrationPainter old) =>
      old.layers != layers || old.progress != progress || old.drift != drift || old.floatDistance != floatDistance;
}

/// Plays a [LayeredIllustration]: the pieces arrive over [buildDuration], then the drawing floats very gently for as
/// long as it is [active]. See [IllustrationPlayer] for when it runs and when it rests.
class AnimatedIllustration extends StatelessWidget {
  const AnimatedIllustration({
    super.key,
    required this.layers,
    this.active = true,
    this.buildDuration = const Duration(milliseconds: 900),
    this.floatPeriod = const Duration(milliseconds: 3200),
  });

  final List<IllustrationLayer> layers;

  /// True while the illustration can be seen.
  final bool active;

  final Duration buildDuration;

  /// One full rise and fall of the float.
  final Duration floatPeriod;

  @override
  Widget build(BuildContext context) {
    return IllustrationPlayer(
      active: active,
      buildDuration: buildDuration,
      floatPeriod: floatPeriod,
      builder: (context, progress, drift) => LayeredIllustration(layers: layers, progress: progress, drift: drift),
    );
  }
}

/// Owns the two clocks every welcome picture runs on, drawn or photographed: `progress` (0 to 1, the entrance) and
/// `drift` (-1 to 1, the gentle float after it).
///
/// - While it is not [active] (its slide is off screen) nothing runs. It carries on from where it was when it is
///   active again.
/// - With the phone's "reduce motion" setting on, progress is 1 and nothing ever moves.
class IllustrationPlayer extends StatefulWidget {
  const IllustrationPlayer({
    super.key,
    required this.builder,
    this.active = true,
    this.buildDuration = const Duration(milliseconds: 900),
    this.floatPeriod = const Duration(milliseconds: 3200),
  });

  final Widget Function(BuildContext context, Animation<double> progress, Animation<double> drift) builder;
  final bool active;
  final Duration buildDuration;
  final Duration floatPeriod;

  @override
  State<IllustrationPlayer> createState() => _IllustrationPlayerState();
}

class _IllustrationPlayerState extends State<IllustrationPlayer> with TickerProviderStateMixin {
  late final AnimationController _build = AnimationController(vsync: this, duration: widget.buildDuration)
    ..addStatusListener(_onBuildStatus);
  late final AnimationController _float = AnimationController(vsync: this, duration: widget.floatPeriod);
  late final Animation<double> _drift = _float.drive(const _Sine());

  bool _reduced = false;

  void _onBuildStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    _sync();
  }

  @override
  void didUpdateWidget(IllustrationPlayer old) {
    super.didUpdateWidget(old);
    _build.duration = widget.buildDuration;
    _float.duration = widget.floatPeriod;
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
    if (!widget.active) {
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
    _build.dispose();
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _build, _drift);
}

/// One smooth rise and fall per turn of the controller, starting and ending at rest in the middle.
class _Sine extends Animatable<double> {
  const _Sine();

  @override
  double transform(double t) => math.sin(2 * math.pi * t);
}
