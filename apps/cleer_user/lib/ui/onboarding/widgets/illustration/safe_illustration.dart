import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/widgets.dart';

/// Welcome slide 1: a safe pops in, its door swings open, naira notes drop in, the door closes and the dial turns
/// to lock. Drawn in Cleer's own colours; the finished drawing is the closed, locked safe.
const List<IllustrationLayer> safeLayers = <IllustrationLayer>[
  IllustrationLayer(name: 'shadow', paint: _shadow, floats: false),
  IllustrationLayer(name: 'body', paint: _body),
  IllustrationLayer(name: 'inside', paint: _inside),
  IllustrationLayer(name: 'notes', paint: _notes),
  IllustrationLayer(name: 'door', paint: _door),
  IllustrationLayer(name: 'lock light', paint: _lockLight),
];

// The story, as shares of the whole (about 900 ms): each piece starts before the one before it has finished.
const _popEnd = 0.28;
const _openFrom = 0.22, _openTo = 0.44;
const _notesFrom = 0.36, _noteGap = 0.07, _noteTime = 0.22;
const _closeFrom = 0.70, _closeTo = 0.86;
const _dialFrom = 0.82;

const _opening = Rect.fromLTRB(72, 68, 228, 232);

/// The safe grows from small to full size from where it stands, a little past full size on the way.
void _pop(Canvas canvas, IllustrationFrame f) {
  final s = lerpDouble(0.25, 1, f.span(0, _popEnd, Curves.easeOutBack))!;
  canvas
    ..translate(150, 244)
    ..scale(s)
    ..translate(-150, -244);
}

/// How far the door is open: 0 shut, 1 wide open.
double _open(IllustrationFrame f) =>
    f.span(_openFrom, _openTo, Curves.easeOutBack) - f.span(_closeFrom, _closeTo, Curves.easeInOutCubic);

void _shadow(Canvas canvas, IllustrationFrame f) {
  final s = lerpDouble(0.25, 1, f.span(0, _popEnd, Curves.easeOut))! * (1 - 0.04 * f.drift);
  canvas.drawOval(
    Rect.fromCenter(center: const Offset(150, 262), width: 208 * s, height: 20 * s),
    Paint()..color = AppColors.splashEdge.withValues(alpha: 0.6),
  );
}

void _body(Canvas canvas, IllustrationFrame f) {
  _pop(canvas, f);
  final paint = Paint()..color = AppColors.blue700;
  // Feet.
  canvas
    ..drawRRect(RRect.fromLTRBR(86, 232, 116, 254, const Radius.circular(6)), paint)
    ..drawRRect(RRect.fromLTRBR(184, 232, 214, 254, const Radius.circular(6)), paint);
  // The case, with a darker foot of shade.
  canvas.drawRRect(RRect.fromLTRBR(58, 54, 242, 246, const Radius.circular(24)), paint);
  paint.color = AppColors.primaryBlue;
  canvas.drawRRect(RRect.fromLTRBR(58, 54, 242, 238, const Radius.circular(24)), paint);
  // Hinges, on the side the door swings from.
  paint.color = AppColors.blue700;
  canvas
    ..drawRRect(RRect.fromLTRBR(62, 88, 72, 112, const Radius.circular(4)), paint)
    ..drawRRect(RRect.fromLTRBR(62, 188, 72, 212, const Radius.circular(4)), paint);
}

void _inside(Canvas canvas, IllustrationFrame f) {
  if (_open(f) <= 0.01) return;
  _pop(canvas, f);
  final paint = Paint()..color = AppColors.splashEdge;
  canvas.drawRRect(RRect.fromRectAndRadius(_opening, const Radius.circular(14)), paint);
  // A shelf.
  paint.color = AppColors.blue800;
  canvas.drawRRect(RRect.fromLTRBR(72, 140, 228, 146, const Radius.circular(3)), paint);
}

void _notes(Canvas canvas, IllustrationFrame f) {
  if (_open(f) <= 0.01) return;
  _pop(canvas, f);
  canvas.clipRRect(RRect.fromLTRBR(72, -60, 228, 232, const Radius.circular(14)));
  const rest = <Offset>[Offset(146, 208), Offset(156, 194), Offset(149, 180)];
  const tilt = <double>[-0.10, 0.07, -0.03];
  for (var i = 0; i < rest.length; i++) {
    final from = _notesFrom + i * _noteGap;
    final t = f.span(from, from + _noteTime, Curves.easeOutBack);
    if (t <= 0) continue;
    canvas
      ..save()
      ..translate(rest[i].dx, lerpDouble(-40, rest[i].dy, t)!)
      ..rotate(lerpDouble(tilt[i] * 5, tilt[i], t.clamp(0.0, 1.0).toDouble())!);
    _note(canvas);
    canvas.restore();
  }
}

/// One naira note, centred on (0, 0).
void _note(Canvas canvas) {
  final note = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 104, height: 52), const Radius.circular(8));
  canvas
    ..drawRRect(note, Paint()..color = AppColors.primary)
    ..drawRRect(
      note.deflate(5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = AppColors.green800.withValues(alpha: 0.45),
    )
    ..drawCircle(Offset.zero, 15, Paint()..color = AppColors.green200);
  // The naira sign: an N with two bars.
  final sign = Path()
    ..moveTo(-4.5, 7.5)
    ..lineTo(-4.5, -7.5)
    ..lineTo(4.5, 7.5)
    ..lineTo(4.5, -7.5)
    ..moveTo(-8, -2.4)
    ..lineTo(8, -2.4)
    ..moveTo(-8, 2.4)
    ..lineTo(8, 2.4);
  canvas.drawPath(
    sign,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = AppColors.green1000,
  );
}

void _door(Canvas canvas, IllustrationFrame f) {
  _pop(canvas, f);
  final open = _open(f);
  // The door swings on its left edge: as it opens it is seen more and more edge-on, and a little taller for being
  // nearer.
  final across = math.max(0.1, 1 - 0.86 * open);
  canvas
    ..translate(_opening.left, _opening.center.dy)
    ..scale(across, 1 + 0.05 * open.clamp(0.0, 1.2).toDouble());
  final w = _opening.width, h = _opening.height;
  final shade = open.clamp(0.0, 1.0).toDouble();
  final door = RRect.fromLTRBR(0, -h / 2, w, h / 2, const Radius.circular(14));
  canvas
    ..drawRRect(door, Paint()..color = Color.lerp(AppColors.blueWash, AppColors.blue200, shade)!)
    ..drawRRect(
      door.deflate(8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = AppColors.blue200,
    );
  // The handle.
  canvas.drawRRect(RRect.fromLTRBR(w - 34, -16, w - 22, 16, const Radius.circular(6)), Paint()..color = AppColors.brandDeep);
  // The dial: a ring with marks, and a pointer that turns to lock once the door is shut.
  const centre = Offset(66, 0);
  canvas
    ..drawCircle(centre, 34, Paint()..color = AppColors.brandDeep)
    ..drawCircle(centre, 25, Paint()..color = AppColors.blue100);
  final mark = Paint()
    ..strokeWidth = 3
    ..strokeCap = StrokeCap.round
    ..color = AppColors.blue400;
  for (var i = 0; i < 8; i++) {
    final a = i * math.pi / 4;
    final dir = Offset(math.cos(a), math.sin(a));
    canvas.drawLine(centre + dir * 18, centre + dir * 21, mark);
  }
  final turn = f.span(_dialFrom, 1, Curves.easeOutBack) * 1.5 * math.pi;
  canvas
    ..save()
    ..translate(centre.dx, centre.dy)
    ..rotate(turn)
    ..drawLine(
      const Offset(0, 4),
      const Offset(0, -15),
      Paint()
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..color = AppColors.brandDeep,
    )
    ..drawCircle(Offset.zero, 6, Paint()..color = AppColors.brandDeep)
    ..restore();
}

/// A small light on the case that turns Cleer green when the dial has locked.
void _lockLight(Canvas canvas, IllustrationFrame f) {
  _pop(canvas, f);
  final on = f.span(0.94, 1);
  canvas.drawCircle(const Offset(150, 61.5), 3.5, Paint()..color = Color.lerp(AppColors.blue700, AppColors.primary, on)!);
}
