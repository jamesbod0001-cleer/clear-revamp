import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/widgets.dart';

/// Welcome slide 3: two hands slide in from each side, meet and shake once, with a few small sparkles. The hands
/// are in Cleer's green and blue, so they are nobody in particular.
const List<IllustrationLayer> handshakeLayers = <IllustrationLayer>[
  IllustrationLayer(name: 'left hand', paint: _leftHand),
  IllustrationLayer(name: 'right hand', paint: _rightHand),
  IllustrationLayer(name: 'sparkles', paint: _sparkles),
];

const _size = 1.45;
const _slideEnd = 0.46;
const _shakeFrom = 0.50, _shakeTo = 0.86;
const _sparklesFrom = 0.58, _sparkleGap = 0.07, _sparkleTime = 0.22;

/// One hand and its sleeve, drawn as the left one; the right one is the same, mirrored.
void _hand(Canvas canvas, IllustrationFrame f, {required bool mirrored, required Color hand, required Color sleeve, required bool inFront}) {
  final slide = f.span(0, _slideEnd, Curves.easeOutBack);
  // One shake: up, down and back to rest, the two hands moving as one.
  final shake = math.sin(2 * math.pi * f.span(_shakeFrom, _shakeTo, Curves.easeInOut));
  canvas
    ..translate(150, 158 - 14 * shake)
    // Bold and large: the clasp fills the middle of the picture and the sleeves run off its sides.
    ..scale(mirrored ? -_size : _size, _size)
    ..translate((slide - 1) * 200, 0)
    ..rotate(-0.14 + 0.03 * shake);
  final paint = Paint()..color = sleeve;
  canvas.drawRRect(RRect.fromLTRBR(-200, -22, -62, 22, const Radius.circular(10)), paint);
  paint.color = AppColors.brandLine;
  canvas.drawRRect(RRect.fromLTRBR(-78, -25, -58, 25, const Radius.circular(6)), paint);
  paint.color = hand;
  // The thumb, then the palm and fingers as one bold shape.
  canvas
    ..save()
    ..translate(-20, -22)
    ..rotate(-0.5)
    ..drawRRect(RRect.fromLTRBR(-13, -17, 13, 12, const Radius.circular(13)), paint)
    ..restore()
    ..drawRRect(RRect.fromLTRBR(-64, -24, 26, 24, const Radius.circular(24)), paint);
  if (inFront) {
    // The fingers of the hand in front, wrapped over the other.
    final groove = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = AppColors.blue700.withValues(alpha: 0.55);
    for (final y in <double>[-10, 0, 10]) {
      canvas.drawLine(Offset(-6, y), Offset(18, y), groove);
    }
  }
}

void _leftHand(Canvas canvas, IllustrationFrame f) =>
    _hand(canvas, f, mirrored: false, hand: AppColors.primary, sleeve: AppColors.blueWash, inFront: false);

void _rightHand(Canvas canvas, IllustrationFrame f) =>
    _hand(canvas, f, mirrored: true, hand: AppColors.primaryBlue, sleeve: AppColors.blue200, inFront: true);

void _sparkles(Canvas canvas, IllustrationFrame f) {
  const at = <Offset>[Offset(150, 62), Offset(84, 88), Offset(218, 92), Offset(190, 40)];
  const size = <double>[17, 10, 11, 8];
  const colour = <Color>[AppColors.amberBright, AppColors.onHero, AppColors.primary, AppColors.onHero];
  for (var i = 0; i < at.length; i++) {
    final from = _sparklesFrom + i * _sparkleGap;
    final t = f.span(from, from + _sparkleTime, Curves.easeOutBack);
    if (t <= 0) continue;
    final r = size[i];
    // A four-pointed star with pinched sides.
    final star = Path()
      ..moveTo(0, -r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..quadraticBezierTo(0, 0, 0, r)
      ..quadraticBezierTo(0, 0, -r, 0)
      ..quadraticBezierTo(0, 0, 0, -r)
      ..close();
    canvas
      ..save()
      ..translate(at[i].dx, at[i].dy)
      ..rotate(lerpDouble(0.8, 0, t.clamp(0.0, 1.0).toDouble())!)
      ..scale(t)
      ..drawPath(star, Paint()..color = colour[i])
      ..restore();
  }
}
