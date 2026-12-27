import 'dart:ui' show lerpDouble;

import 'package:cleer/ui/core/art/art_pieces.dart';
import 'package:cleer/ui/core/art/art_sheet.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/illustration_parts.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:flutter/widgets.dart';

/// Welcome slide 2: a parcel lands, its flaps open, a shield rises out of it and a tick draws itself.
const Duration parcelStory = Duration(milliseconds: 1900);

const List<IllustrationLayer> parcelLayers = <IllustrationLayer>[
  IllustrationLayer(name: 'glow', paint: _glow, floats: false, foldBy: Offset.zero, pivot: Offset(150, 150)),
  IllustrationLayer(name: 'shadow', paint: _shadow, floats: false, foldAfter: 0.4, foldBy: Offset.zero),
  IllustrationLayer(name: 'parcel back', paint: _back, foldAfter: 0.4),
  IllustrationLayer(name: 'shield', paint: _shield, pivot: Offset(150, 205), foldAfter: 0.12, foldBy: Offset(0, 20)),
  IllustrationLayer(name: 'tick', paint: _tick, pivot: Offset(150, 205), foldAfter: 0.12, foldBy: Offset(0, 20)),
  IllustrationLayer(name: 'parcel front', paint: _front, foldAfter: 0.4),
  IllustrationLayer(name: 'sparkles', paint: _sparkles, pivot: Offset(150, 130)),
];

const _stand = Offset(150, 262);

double _pop(IllustrationFrame f) => lerpDouble(0.15, 1, f.span(0, 0.20, Curves.easeOutBack))!;

/// The flaps: every pose in turn, the last one a little too far, then back to rest one before it.
int _flaps(IllustrationFrame f) {
  final last = ParcelArt.back.length - 1;
  final t = f.span(0.18, 0.42, Curves.easeOutQuad);
  if (t < 1) return (t * last).round();
  return f.progress < 0.50 ? last : last - 1;
}

void _glow(Canvas canvas, IllustrationFrame f) => paintGlow(canvas, f, centre: const Offset(150, 130));

void _shadow(Canvas canvas, IllustrationFrame f) => paintGround(canvas, f, Rect.fromCenter(center: const Offset(158, 268), width: 250, height: 32));

void _back(Canvas canvas, IllustrationFrame f) {
  if (f.sheet == null) return;
  canvas.drawPiece(f.sheet!, ParcelArt.back[_flaps(f)], scale: _pop(f), pivot: _stand);
}

void _front(Canvas canvas, IllustrationFrame f) {
  if (f.sheet == null) return;
  canvas.drawPiece(f.sheet!, ParcelArt.front[_flaps(f)], scale: _pop(f), pivot: _stand);
}

void _rise(Canvas canvas, IllustrationFrame f, ArtPiece piece) {
  final up = f.span(0.38, 0.64, Curves.easeOutBack);
  if (f.progress <= 0.38 || f.sheet == null) return;
  canvas.drawPiece(
    f.sheet!,
    piece,
    shift: Offset(0, 92 * (1 - up)),
    scale: lerpDouble(0.35, 1, up)!,
    turn: -0.22 * (1 - up),
    pivot: ParcelArt.shield.first.place.center,
  );
}

void _shield(Canvas canvas, IllustrationFrame f) => _rise(canvas, f, ParcelArt.shield.first);

void _tick(Canvas canvas, IllustrationFrame f) {
  final t = f.span(0.62, 0.80, Curves.easeInOutQuad);
  if (t <= 0) return;
  _rise(canvas, f, ParcelArt.tick.at(t));
}

void _sparkles(Canvas canvas, IllustrationFrame f) {
  paintSpark(canvas, f, ParcelArt.sparkGold, const Offset(46, 58), 36, 0.76);
  paintSpark(canvas, f, ParcelArt.sparkMint, const Offset(252, 40), 25, 0.81, beat: -1);
  paintSpark(canvas, f, ParcelArt.sparkSky, const Offset(278, 104), 17, 0.86);
}
