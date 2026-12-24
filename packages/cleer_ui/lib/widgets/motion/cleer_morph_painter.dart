import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:cleer_ui/themes/tokens/cleer_motion.dart';
import 'package:flutter/widgets.dart';

/// What the badge carries once the petals have merged.
enum CleerBadgeMark { tick, shield, none }

/// Draws every stage of the morph in one pass: boxes or a bloom, the ring of petals, the scalloped badge and its mark.
///
/// One painter, no blur and no saved layers, so it stays cheap on a 2 GB Android phone. It repaints from its four
/// animations directly; the widget around it does not rebuild per frame.
///
/// - [form] 0 → 1: the petals travel from where they start (the code boxes, or the centre) to the ring.
/// - [turn] 0 → 1: one full turn of the ring.
/// - [merge] 0 → 1: the petals close into the badge. It may pass 1 briefly (the soft spring).
/// - [mark] 0 → 1: the tick draws, or the shield appears.
class CleerMorphPainter extends CustomPainter {
  CleerMorphPainter({
    required this.form,
    required this.turn,
    required this.merge,
    required this.mark,
    required this.ringSize,
    required this.petalStart,
    required this.petalEnd,
    required this.badgeColor,
    required this.markColor,
    this.markKind = CleerBadgeMark.tick,
    this.boxSize,
    this.boxGap = 8,
    this.boxRadius = 8,
  }) : super(repaint: Listenable.merge(<Listenable>[form, turn, merge, mark]));

  final Animation<double> form;
  final Animation<double> turn;
  final Animation<double> merge;
  final Animation<double> mark;

  /// The ring's and the badge's outer width.
  final double ringSize;

  /// Petal colours run from [petalStart] (first petal) to [petalEnd] (last).
  final Color petalStart;
  final Color petalEnd;
  final Color badgeColor;
  final Color markColor;
  final CleerBadgeMark markKind;

  /// When set, the petals start as a centred row of [CleerMotion.petals] boxes this size. When null they bloom from
  /// the centre.
  final Size? boxSize;
  final double boxGap;
  final double boxRadius;

  static const int _n = CleerMotion.petals;

  /// The share of [form] one petal uses, and the share each later petal waits.
  static final double _span = CleerMotion.petalForm.inMilliseconds / CleerMotion.ringForm.inMilliseconds;
  static final double _stagger = CleerMotion.petalStagger.inMilliseconds / CleerMotion.ringForm.inMilliseconds;

  /// Where box [i] sits in a canvas of [size]: a centred row.
  Rect boxRect(int i, Size size) {
    final b = boxSize!;
    final rowWidth = _n * b.width + (_n - 1) * boxGap;
    final left = (size.width - rowWidth) / 2 + i * (b.width + boxGap);
    final top = (size.height - b.height) / 2;
    return Rect.fromLTWH(left, top, b.width, b.height);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final f = _unit(form.value);
    final m = merge.value;
    if (f <= 0 && m <= 0) return;

    final centre = size.center(Offset.zero);
    final d = ringSize;
    final mColour = _unit(m);

    // The ring: petals are short rounded bars lying along the circle. The badge: the same six, grown into round lobes
    // that overlap a centre disc, which is what makes the scalloped edge.
    final ringRadius = lerpDouble(d * 0.33, d * 0.27, m)!;
    final petalLong = lerpDouble(d * 0.30, d * 0.36, m)!;
    final petalShort = lerpDouble(d * 0.20, d * 0.36, m)!;

    final paint = Paint()..isAntiAlias = true;

    if (m > 0) {
      paint.color = badgeColor.withValues(alpha: mColour);
      canvas.drawCircle(centre, d * 0.34 * math.min(m, 1.0), paint);
    }

    for (var i = 0; i < _n; i++) {
      final t = CleerMotion.petalCurve.transform(_unit((f - i * _stagger) / _span));
      final angle = -math.pi / 2 + i * 2 * math.pi / _n + turn.value * 2 * math.pi;
      final onRing = centre + Offset(math.cos(angle), math.sin(angle)) * ringRadius;
      // A bar looks the same turned half way round, so each petal takes the shorter way to its angle.
      final along = _halfTurn(angle + math.pi / 2);

      final Offset at;
      final double w;
      final double h;
      final double corner;
      final double rotation;
      final double alpha;
      if (boxSize != null) {
        final box = boxRect(i, size);
        at = Offset.lerp(box.center, onRing, t)!;
        w = lerpDouble(box.width, petalLong, t)!;
        h = lerpDouble(box.height, petalShort, t)!;
        corner = lerpDouble(boxRadius, math.min(petalLong, petalShort) / 2, t)!;
        rotation = along * t;
        // The boxes fill with colour first, then curl away.
        alpha = _unit(f / 0.12);
      } else {
        at = Offset.lerp(centre, onRing, t)!;
        w = petalLong * t;
        h = petalShort * t;
        corner = math.min(w, h) / 2;
        rotation = along;
        alpha = t;
      }
      if (w <= 0 || h <= 0 || alpha <= 0) continue;

      final petal = Color.lerp(petalStart, petalEnd, i / (_n - 1))!;
      paint.color = Color.lerp(petal, badgeColor, mColour)!.withValues(alpha: alpha);
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(rotation)
        ..drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: w, height: h), Radius.circular(corner)),
          paint,
        )
        ..restore();
    }

    final k = _unit(mark.value);
    if (k <= 0 || markKind == CleerBadgeMark.none) return;
    switch (markKind) {
      case CleerBadgeMark.tick:
        _drawTick(canvas, centre, d, k, markColor, d * 0.075);
      case CleerBadgeMark.shield:
        _drawShield(canvas, centre, d, k);
      case CleerBadgeMark.none:
        break;
    }
  }

  /// The tick draws itself from its short stroke to the end of its long one.
  void _drawTick(Canvas canvas, Offset centre, double d, double k, Color colour, double width, [double scale = 1]) {
    final tick = Path()
      ..moveTo(centre.dx - d * 0.15 * scale, centre.dy + d * 0.01 * scale)
      ..lineTo(centre.dx - d * 0.045 * scale, centre.dy + d * 0.115 * scale)
      ..lineTo(centre.dx + d * 0.16 * scale, centre.dy - d * 0.105 * scale);
    final stroke = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = colour;
    for (final metric in tick.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * k), stroke);
    }
  }

  /// The shield fades in, then its own small tick draws.
  void _drawShield(Canvas canvas, Offset centre, double d, double k) {
    final x = centre.dx;
    final y = centre.dy;
    final shield = Path()
      ..moveTo(x, y - d * 0.20)
      ..lineTo(x + d * 0.15, y - d * 0.14)
      ..lineTo(x + d * 0.15, y + d * 0.01)
      ..quadraticBezierTo(x + d * 0.15, y + d * 0.14, x, y + d * 0.21)
      ..quadraticBezierTo(x - d * 0.15, y + d * 0.14, x - d * 0.15, y + d * 0.01)
      ..lineTo(x - d * 0.15, y - d * 0.14)
      ..close();
    final body = _unit(k / 0.5);
    canvas.drawPath(
      shield,
      Paint()
        ..isAntiAlias = true
        ..color = markColor.withValues(alpha: body),
    );
    final inner = _unit((k - 0.5) / 0.5);
    if (inner > 0) _drawTick(canvas, centre, d, inner, badgeColor, d * 0.05, 0.55);
  }

  static double _unit(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

  /// [angle] brought into (-π/2, π/2].
  static double _halfTurn(double angle) {
    var a = angle % math.pi;
    if (a > math.pi / 2) a -= math.pi;
    return a;
  }

  @override
  bool shouldRepaint(CleerMorphPainter old) =>
      old.form != form ||
      old.turn != turn ||
      old.merge != merge ||
      old.mark != mark ||
      old.ringSize != ringSize ||
      old.petalStart != petalStart ||
      old.petalEnd != petalEnd ||
      old.badgeColor != badgeColor ||
      old.markColor != markColor ||
      old.markKind != markKind ||
      old.boxSize != boxSize ||
      old.boxGap != boxGap ||
      old.boxRadius != boxRadius;
}
