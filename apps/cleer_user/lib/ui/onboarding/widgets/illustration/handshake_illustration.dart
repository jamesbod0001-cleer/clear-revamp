import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:cleer/ui/core/art/art_pieces.dart';
import 'package:cleer/ui/core/art/art_sheet.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/illustration_parts.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:flutter/widgets.dart';

/// Welcome slide 3: two hands come in from each side, meet and shake, and the money and the parcel pop up between the
/// buyer and the seller.
const Duration handshakeStory = Duration(milliseconds: 1900);

const List<IllustrationLayer> handshakeLayers = <IllustrationLayer>[
  IllustrationLayer(name: 'glow', paint: _glow, floats: false, foldBy: Offset.zero, pivot: Offset(150, 150)),
  IllustrationLayer(name: 'right hand', paint: _right, pivot: Offset(300, 200), foldAfter: 0.3, foldBy: Offset(60, 20)),
  IllustrationLayer(name: 'left hand', paint: _left, pivot: Offset(0, 200), foldAfter: 0.3, foldBy: Offset(-60, 20)),
  IllustrationLayer(name: 'grip', paint: _grip, pivot: Offset(300, 200), foldAfter: 0.3, foldBy: Offset(60, 20)),
  IllustrationLayer(name: 'coin', paint: _coin, pivot: Offset(92, 90), foldBy: Offset(-14, -20), foldTurn: -0.8),
  IllustrationLayer(name: 'parcel', paint: _parcel, pivot: Offset(206, 90), foldAfter: 0.08, foldBy: Offset(14, -20), foldTurn: 0.8),
  IllustrationLayer(name: 'sparkles', paint: _sparkles, pivot: Offset(150, 100)),
];

const _meet = 0.36;

void _glow(Canvas canvas, IllustrationFrame f) => paintGlow(canvas, f, centre: const Offset(150, 165), radius: 190);

/// Up and down twice, dying away, once the hands have met.
double _shake(IllustrationFrame f) {
  final t = f.span(_meet + 0.02, 0.74);
  return math.sin(t * math.pi * 4) * 9 * (1 - t);
}

void _hand(Canvas canvas, IllustrationFrame f, ArtPiece piece, double side, {double opacity = 1}) {
  if (f.sheet == null) return;
  // The swipe brings them into view, still apart; then they meet.
  final near = 0.52 * f.span(0, AnimatedIllustration.swipeShare, Curves.easeOut) + 0.48 * f.span(AnimatedIllustration.swipeShare, _meet, Curves.easeOutBack);
  // The arm turns about its elbow, far out to the side, so both hands move together where they meet.
  canvas.drawPiece(
    f.sheet!,
    piece,
    shift: Offset(side * 170 * (1 - near), 26 * (1 - near)),
    turn: -side * _shake(f) / 170 + side * 0.10 * (1 - near),
    pivot: Offset(150 + side * 170, 190),
    opacity: opacity,
  );
}

void _left(Canvas canvas, IllustrationFrame f) => _hand(canvas, f, HandshakeArt.leftHand.first, -1);
void _right(Canvas canvas, IllustrationFrame f) => _hand(canvas, f, HandshakeArt.rightHand.first, 1);

/// The right hand's thumb and fingertips close over the left hand as they meet.
void _grip(Canvas canvas, IllustrationFrame f) =>
    _hand(canvas, f, HandshakeArt.rightGrip.first, 1, opacity: f.span(_meet - 0.10, _meet - 0.05));

void _pop(Canvas canvas, IllustrationFrame f, ArtPiece piece, double from, double beat) {
  final on = f.span(from, from + 0.18, Curves.easeOutBack);
  if (on <= 0 || f.sheet == null) return;
  canvas.drawPiece(
    f.sheet!,
    piece,
    shift: Offset(0, lerpDouble(60, 0, on)! + 2.5 * beat * f.drift),
    scale: on,
    turn: 0.5 * beat * (1 - on) + 0.03 * beat * f.drift,
  );
}

void _coin(Canvas canvas, IllustrationFrame f) => _pop(canvas, f, HandshakeArt.coin.first, 0.56, 1);
void _parcel(Canvas canvas, IllustrationFrame f) => _pop(canvas, f, HandshakeArt.parcel.first, 0.63, -1);

void _sparkles(Canvas canvas, IllustrationFrame f) {
  paintSpark(canvas, f, HandshakeArt.sparkMint, const Offset(149, 40), 30, 0.76);
  paintSpark(canvas, f, HandshakeArt.sparkSky, const Offset(28, 88), 19, 0.81, beat: -1);
  paintSpark(canvas, f, HandshakeArt.sparkGold, const Offset(272, 82), 23, 0.86);
}
