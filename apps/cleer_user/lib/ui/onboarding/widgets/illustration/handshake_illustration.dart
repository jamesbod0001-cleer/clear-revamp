import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/widgets.dart';

/// Welcome slide 3: two people's hands slide in from each side, meet and shake once, with a few small sparkles.
/// Real hands: fingers gripping, a thumb with its nail, shirt cuffs, two skin tones.
const List<IllustrationLayer> handshakeLayers = <IllustrationLayer>[
  IllustrationLayer(name: 'left hand', paint: _leftHand),
  IllustrationLayer(name: 'right hand', paint: _rightHand),
  IllustrationLayer(name: 'sparkles', paint: _sparkles),
];

const _slideEnd = 0.46;
const _shakeFrom = 0.50, _shakeTo = 0.86;
const _sparklesFrom = 0.58, _sparkleGap = 0.07, _sparkleTime = 0.22;

const _skinDeep = AppColors.cFF7A4A1E;
const _skinWarm = AppColors.cFFC39E71;
const _nail = AppColors.cFFF3DFCB;

/// Moves the canvas for one arm: in from its own side, then the single shake the two hands make together.
void _place(Canvas canvas, IllustrationFrame f, {required double from}) {
  final slide = f.span(0, _slideEnd, Curves.easeOutBack);
  final shake = math.sin(2 * math.pi * f.span(_shakeFrom, _shakeTo, Curves.easeInOut));
  canvas
    ..translate(150, 160)
    ..rotate(0.03 * shake)
    ..translate(-150 + from * (1 - slide), -160 - 14 * shake);
}

/// A filled shape with softly rounded corners.
void _shape(Canvas canvas, List<Offset> points, double soften, Color color) {
  final path = Path()..addPolygon(points, true);
  canvas
    ..drawPath(path, Paint()..color = color)
    ..drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = soften
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
}

/// A finger or thumb: a thick stroke with round ends.
void _finger(Canvas canvas, Offset from, Offset to, double width, Color color) {
  canvas.drawLine(
    from,
    to,
    Paint()
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..color = color,
  );
}

/// The hand from the left: a white shirt sleeve and cuff, the palm, and the fingertips that wrap under the other
/// hand.
void _leftHand(Canvas canvas, IllustrationFrame f) {
  _place(canvas, f, from: -230);
  _shape(canvas, const [Offset(-90, 150), Offset(64, 134), Offset(70, 196), Offset(-90, 214)], 6, AppColors.blueWash);
  _shape(canvas, const [Offset(60, 131), Offset(78, 129), Offset(84, 198), Offset(66, 200)], 4, AppColors.brandLine);
  _shape(
    canvas,
    const [Offset(80, 146), Offset(118, 130), Offset(176, 136), Offset(180, 172), Offset(150, 186), Offset(84, 182)],
    10,
    _skinDeep,
  );
  _finger(canvas, const Offset(170, 176), const Offset(178, 196), 13, _skinDeep);
  _finger(canvas, const Offset(185, 176), const Offset(193, 194), 13, _skinDeep);
  _finger(canvas, const Offset(200, 172), const Offset(207, 188), 12, _skinDeep);
}

/// The hand from the right, in front: a blue sleeve with a white cuff, the back of the hand, four fingers gripping
/// and the thumb over the top.
void _rightHand(Canvas canvas, IllustrationFrame f) {
  _place(canvas, f, from: 230);
  _shape(canvas, const [Offset(390, 150), Offset(236, 134), Offset(230, 196), Offset(390, 214)], 6, AppColors.blue700);
  _shape(canvas, const [Offset(240, 131), Offset(222, 129), Offset(216, 198), Offset(234, 200)], 4, AppColors.blueWash);
  _shape(
    canvas,
    const [Offset(220, 146), Offset(182, 128), Offset(140, 132), Offset(134, 150), Offset(142, 184), Offset(216, 182)],
    10,
    _skinWarm,
  );
  const tips = <Offset>[Offset(110, 135), Offset(107, 149), Offset(108, 163), Offset(112, 176)];
  for (var i = 0; i < tips.length; i++) {
    _finger(canvas, Offset(146, 132 + 14.0 * i), tips[i], 13.5, _skinWarm);
  }
  // The lines between the fingers.
  final line = Paint()
    ..strokeWidth = 2
    ..strokeCap = StrokeCap.round
    ..color = AppColors.cFF3D2300.withValues(alpha: 0.3);
  canvas
    ..drawLine(const Offset(114, 141.5), const Offset(150, 139), line)
    ..drawLine(const Offset(112, 155.5), const Offset(150, 153), line)
    ..drawLine(const Offset(114, 169.5), const Offset(150, 167), line);
  // The thumb and its nail.
  _finger(canvas, const Offset(170, 127), const Offset(128, 116), 19, _skinWarm);
  _finger(canvas, const Offset(134, 117), const Offset(128, 115.5), 9, _nail);
}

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
