import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/widgets.dart';

/// A welcome picture made from a photograph: real people, melting into the page with no frame, a touch of Cleer's
/// navy over it so it sits in the page's colours, and a small drawn Cleer badge.
///
/// It runs on the same two clocks as the drawn illustrations. As [progress] goes from 0 to 1 the photograph pops in
/// with a slight overshoot and settles from a little too close to its true size, and then the badge arrives and
/// finishes its own story. [drift] floats the whole picture very gently.
///
/// The picture is decoration: the words on the slide carry the meaning, so it is hidden from screen readers.
class PhotoIllustration extends StatelessWidget {
  const PhotoIllustration({
    super.key,
    required this.photo,
    required this.badge,
    required this.progress,
    this.drift = const AlwaysStoppedAnimation<double>(0),
  });

  /// The photograph, filling its frame (BoxFit.cover).
  final Widget photo;

  /// The drawn badge near the bottom right. It plays over the last 55% of the story.
  final List<IllustrationLayer> badge;

  final Animation<double> progress;
  final Animation<double> drift;

  @override
  Widget build(BuildContext context) {
    // The photograph fades to nothing towards its edges, so the page's own gradient shows through and there is no
    // hard edge anywhere. The mask is rasterised once and then only moved, inside the repaint boundary below.
    final blended = ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => RadialGradient(
        radius: 0.5,
        // Only the mask's opacity matters: solid in the middle, nothing at the edge.
        colors: <Color>[
          AppColors.white,
          AppColors.white,
          AppColors.white.withValues(alpha: 0.45),
          AppColors.white.withValues(alpha: 0),
        ],
        stops: const <double>[0, 0.5, 0.8, 1],
        transform: const _Widen(1.36),
      ).createShader(bounds),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(color: AppColors.secondary.withValues(alpha: 0.22)),
        child: _Settle(progress: progress, child: photo),
      ),
    );
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[progress, drift]),
          builder: (context, child) {
            final f = IllustrationFrame(progress: progress.value.clamp(0.0, 1.0).toDouble(), drift: drift.value);
            if (f.progress <= 0) return const SizedBox.expand();
            final pop = lerpDouble(0.3, 1, f.span(0, 0.42, Curves.easeOutBack))!;
            return Transform.translate(
              offset: Offset(0, 4 * f.drift),
              child: Transform.scale(scale: pop, child: child),
            );
          },
          child: LayoutBuilder(
            builder: (context, box) {
              final badgeSide = math.min(box.maxWidth, box.maxHeight) * 0.3;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(child: ClipRect(child: blended)),
                  Positioned(
                    right: box.maxWidth * 0.13,
                    bottom: box.maxHeight * 0.05,
                    width: badgeSide,
                    height: badgeSide,
                    child: LayeredIllustration(layers: badge, progress: progress),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Stretches the round fade sideways, so it follows the photograph's wide shape.
class _Widen extends GradientTransform {
  const _Widen(this.by);
  final double by;

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) {
    final cx = bounds.center.dx;
    // x' = by * (x - cx) + cx
    return Matrix4.identity()
      ..setEntry(0, 0, by)
      ..setEntry(0, 3, cx * (1 - by));
  }
}

/// The photograph starts a little too close and settles back to its true size.
class _Settle extends AnimatedWidget {
  const _Settle({required this.progress, required this.child}) : super(listenable: progress);

  final Animation<double> progress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = Curves.easeOutCubic.transform(progress.value.clamp(0.0, 1.0).toDouble());
    return Transform.scale(scale: lerpDouble(1.16, 1.02, t)!, child: child);
  }
}

/// The badge on slide 1: a Cleer-green disc pops in and a padlock snaps shut on it.
const List<IllustrationLayer> lockBadgeLayers = <IllustrationLayer>[
  IllustrationLayer(name: 'disc', paint: _disc, floats: false),
  IllustrationLayer(name: 'padlock', paint: _padlock, floats: false),
];

/// The badge on slide 3: a Cleer-green disc pops in and a tick draws itself.
const List<IllustrationLayer> tickBadgeLayers = <IllustrationLayer>[
  IllustrationLayer(name: 'disc', paint: _disc, floats: false),
  IllustrationLayer(name: 'tick', paint: _badgeTick, floats: false),
];

const _discFrom = 0.45, _discTo = 0.72, _markFrom = 0.70;

void _discScale(Canvas canvas, IllustrationFrame f) {
  final s = f.span(_discFrom, _discTo, Curves.easeOutBack);
  canvas
    ..translate(150, 150)
    ..scale(s)
    ..translate(-150, -150);
}

void _disc(Canvas canvas, IllustrationFrame f) {
  if (f.span(_discFrom, _discTo) <= 0) return;
  _discScale(canvas, f);
  canvas
    ..drawCircle(const Offset(150, 150), 138, Paint()..color = AppColors.secondary)
    ..drawCircle(const Offset(150, 150), 118, Paint()..color = AppColors.primary);
}

void _padlock(Canvas canvas, IllustrationFrame f) {
  if (f.span(_discFrom, _discTo) <= 0) return;
  _discScale(canvas, f);
  // The shackle starts lifted and open to one side, and drops shut.
  final shut = f.span(_markFrom, 0.96, Curves.easeOutBack);
  final lift = lerpDouble(26, 0, shut)!;
  final shackle = Path()
    ..moveTo(118, 150 - lift)
    ..lineTo(118, 122 - lift)
    ..arcToPoint(Offset(182, 122 - lift), radius: const Radius.circular(32))
    ..lineTo(182, lerpDouble(122, 150, shut.clamp(0.0, 1.0).toDouble())! - lift);
  canvas
    ..drawPath(
      shackle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 18
        ..strokeCap = StrokeCap.round
        ..color = AppColors.secondary,
    )
    ..drawRRect(RRect.fromLTRBR(96, 144, 204, 222, const Radius.circular(16)), Paint()..color = AppColors.secondary)
    ..drawCircle(const Offset(150, 176), 10, Paint()..color = AppColors.primary)
    ..drawRRect(RRect.fromLTRBR(145, 178, 155, 200, const Radius.circular(5)), Paint()..color = AppColors.primary);
}

void _badgeTick(Canvas canvas, IllustrationFrame f) {
  final k = f.span(_markFrom, 1, Curves.easeOutCubic);
  if (k <= 0) return;
  _discScale(canvas, f);
  final tick = Path()
    ..moveTo(98, 154)
    ..lineTo(134, 190)
    ..lineTo(206, 112);
  final stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 26
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = AppColors.secondary;
  for (final metric in tick.computeMetrics()) {
    canvas.drawPath(metric.extractPath(0, metric.length * k), stroke);
  }
}
