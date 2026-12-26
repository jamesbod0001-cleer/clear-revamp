import 'dart:ui' show lerpDouble;

import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/widgets.dart';

/// Welcome slide 2: a parcel pops in and opens, a shield rises out of it, and a tick draws itself on the shield.
const List<IllustrationLayer> parcelLayers = <IllustrationLayer>[
  IllustrationLayer(name: 'shadow', paint: _shadow, floats: false),
  IllustrationLayer(name: 'box inside', paint: _boxInside),
  IllustrationLayer(name: 'shield', paint: _shield),
  IllustrationLayer(name: 'box', paint: _box),
  IllustrationLayer(name: 'flaps', paint: _flaps),
  IllustrationLayer(name: 'tick', paint: _tick),
];

const _popEnd = 0.26;
const _leftFlapFrom = 0.20, _rightFlapFrom = 0.26, _flapTime = 0.24;
const _shieldFrom = 0.40, _shieldTo = 0.76;
const _tickFrom = 0.72;

void _pop(Canvas canvas, IllustrationFrame f) {
  final s = lerpDouble(0.25, 1, f.span(0, _popEnd, Curves.easeOutBack))!;
  canvas
    ..translate(150, 250)
    ..scale(s)
    ..translate(-150, -250);
}

void _shadow(Canvas canvas, IllustrationFrame f) {
  final s = lerpDouble(0.25, 1, f.span(0, _popEnd, Curves.easeOut))! * (1 - 0.04 * f.drift);
  canvas.drawOval(
    Rect.fromCenter(center: const Offset(150, 262), width: 196 * s, height: 20 * s),
    Paint()..color = AppColors.splashEdge.withValues(alpha: 0.6),
  );
}

/// The dark mouth of the box, seen once the flaps lift. The shield comes up out of it.
void _boxInside(Canvas canvas, IllustrationFrame f) {
  if (f.span(_leftFlapFrom, _leftFlapFrom + _flapTime) <= 0) return;
  _pop(canvas, f);
  canvas.drawRRect(RRect.fromLTRBR(74, 142, 226, 164, const Radius.circular(6)), Paint()..color = AppColors.cFF7A4A1E);
}

/// Moves the canvas to where the shield is: tucked inside the box at first, standing above it at the end.
void _toShield(Canvas canvas, IllustrationFrame f) {
  final t = f.span(_shieldFrom, _shieldTo, Curves.easeOutBack);
  _pop(canvas, f);
  canvas
    ..translate(150, lerpDouble(206, 96, t)!)
    ..scale(lerpDouble(0.6, 1, t.clamp(0.0, 1.0).toDouble())!);
}

Path _shieldPath() {
  const w = 112.0, h = 132.0;
  return Path()
    ..moveTo(0, -h / 2)
    ..quadraticBezierTo(w * 0.28, -h * 0.36, w / 2, -h * 0.36)
    ..lineTo(w / 2, h * 0.02)
    ..quadraticBezierTo(w / 2, h * 0.34, 0, h / 2)
    ..quadraticBezierTo(-w / 2, h * 0.34, -w / 2, h * 0.02)
    ..lineTo(-w / 2, -h * 0.36)
    ..quadraticBezierTo(-w * 0.28, -h * 0.36, 0, -h / 2)
    ..close();
}

void _shield(Canvas canvas, IllustrationFrame f) {
  if (f.span(_shieldFrom, _shieldTo) <= 0) return;
  _toShield(canvas, f);
  final shield = _shieldPath();
  canvas
    ..drawPath(shield, Paint()..color = AppColors.primary)
    // One half a shade deeper, for a little form.
    ..save()
    ..clipPath(shield)
    ..drawRect(const Rect.fromLTRB(0, -80, 80, 80), Paint()..color = AppColors.green700.withValues(alpha: 0.32))
    ..restore();
}

void _box(Canvas canvas, IllustrationFrame f) {
  _pop(canvas, f);
  final body = RRect.fromLTRBR(70, 150, 230, 250, const Radius.circular(10));
  canvas
    ..drawRRect(body, Paint()..color = AppColors.cFFC39E71)
    ..save()
    ..clipRRect(body)
    // The shaded side, and the tape down the middle.
    ..drawRect(const Rect.fromLTRB(178, 150, 230, 250), Paint()..color = AppColors.cFF7A4A1E.withValues(alpha: 0.22))
    ..drawRect(const Rect.fromLTRB(140, 150, 160, 250), Paint()..color = AppColors.cFFF3DFCB)
    ..restore();
  // The address label.
  final ink = Paint()
    ..strokeWidth = 3
    ..strokeCap = StrokeCap.round
    ..color = AppColors.cFF7A4A1E.withValues(alpha: 0.7);
  canvas
    ..drawRRect(RRect.fromLTRBR(84, 208, 128, 238, const Radius.circular(5)), Paint()..color = AppColors.cFFF3DFCB)
    ..drawLine(const Offset(92, 218), const Offset(120, 218), ink)
    ..drawLine(const Offset(92, 228), const Offset(110, 228), ink);
}

/// The two top flaps: lying shut across the top, then swinging up and out, the left one first.
void _flaps(Canvas canvas, IllustrationFrame f) {
  _pop(canvas, f);
  void flap(double hingeX, double from, {required bool mirrored}) {
    final t = f.span(from, from + _flapTime, Curves.easeOutBack);
    final shade = t.clamp(0.0, 1.0).toDouble();
    canvas
      ..save()
      ..translate(hingeX, 150)
      ..scale(mirrored ? -1 : 1, 1)
      ..rotate(-2.25 * t)
      ..drawRRect(
        RRect.fromLTRBR(-2, -13, 82, 1, const Radius.circular(5)),
        Paint()..color = Color.lerp(AppColors.cFFC39E71, AppColors.cFFF3DFCB, shade)!,
      )
      ..restore();
  }

  flap(70, _leftFlapFrom, mirrored: false);
  flap(230, _rightFlapFrom, mirrored: true);
}

/// The tick draws itself on the shield, from its short stroke to the end of its long one.
void _tick(Canvas canvas, IllustrationFrame f) {
  final k = f.span(_tickFrom, 1, Curves.easeOutCubic);
  if (k <= 0) return;
  _toShield(canvas, f);
  final tick = Path()
    ..moveTo(-24, 0)
    ..lineTo(-8, 16)
    ..lineTo(25, -18);
  final stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 11
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = AppColors.secondary;
  for (final metric in tick.computeMetrics()) {
    canvas.drawPath(metric.extractPath(0, metric.length * k), stroke);
  }
}
