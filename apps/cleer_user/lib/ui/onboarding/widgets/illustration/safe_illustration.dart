import 'dart:ui' show lerpDouble;

import 'package:cleer/ui/core/art/art_pieces.dart';
import 'package:cleer/ui/core/art/art_sheet.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/illustration_parts.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:flutter/widgets.dart';

/// Welcome slide 1: a safe pops in, its door swings open, naira drops in, the door closes, its wheel turns and a
/// padlock snaps shut. The money still shows through the window: seen, but not to be touched.
const Duration safeStory = Duration(milliseconds: 2500);

const List<IllustrationLayer> safeLayers = <IllustrationLayer>[
  IllustrationLayer(name: 'glow', paint: _glow, floats: false, foldBy: Offset.zero, pivot: Offset(150, 150)),
  IllustrationLayer(name: 'shadow', paint: _shadow, floats: false, foldAfter: 0.4, foldBy: Offset.zero),
  IllustrationLayer(name: 'body', paint: _body, foldAfter: 0.4),
  IllustrationLayer(name: 'money', paint: _money, foldAfter: 0.4),
  IllustrationLayer(name: 'door', paint: _door, foldAfter: 0.4),
  IllustrationLayer(name: 'padlock', paint: _padlock, pivot: Offset(208, 240), foldAfter: 0.15, foldBy: Offset(26, 34), foldTurn: 0.7),
  IllustrationLayer(name: 'sparkles', paint: _sparkles, pivot: Offset(150, 130)),
];

const _stand = Offset(150, 244);
const _openFrom = 0.15, _openTo = 0.31;
const _closeFrom = 0.63, _closeTo = 0.75;

double _pop(IllustrationFrame f) => lerpDouble(0.15, 1, f.span(0, 0.17, Curves.easeOutBack))!;

void _glow(Canvas canvas, IllustrationFrame f) => paintGlow(canvas, f, centre: const Offset(152, 150));

void _shadow(Canvas canvas, IllustrationFrame f) => paintGround(canvas, f, Rect.fromCenter(center: const Offset(160, 254), width: 250, height: 34));

void _body(Canvas canvas, IllustrationFrame f) {
  if (f.sheet == null) return;
  canvas.drawPiece(f.sheet!, SafeArt.body.first, scale: _pop(f), pivot: _stand);
}

/// How far the door is open: 0 shut, 1 wide.
double _open(IllustrationFrame f) =>
    f.span(_openFrom, _openTo, Curves.easeOutBack) - f.span(_closeFrom, _closeTo, Curves.easeInOutCubic);

void _money(Canvas canvas, IllustrationFrame f) {
  if (f.sheet == null) return;
  const pieces = [SafeArt.notes1, SafeArt.notes2, SafeArt.notes3, SafeArt.coin2, SafeArt.coin1];
  const starts = [0.27, 0.33, 0.39, 0.46, 0.51];
  const from = [Offset(-150, -120), Offset(-120, -170), Offset(-160, -150), Offset(-90, -190), Offset(-130, -170)];
  const spins = [-0.8, 0.9, -0.7, 3.2, -3.6];
  for (var i = 0; i < pieces.length; i++) {
    final t = f.span(starts[i], starts[i] + 0.15);
    if (t <= 0) continue;
    // Across at an even speed and down like a thrown thing, so it arcs into the safe; then a small settle.
    final across = Curves.easeOutQuad.transform(t), down = Curves.easeInQuad.transform(t);
    final land = f.span(starts[i] + 0.15, starts[i] + 0.21);
    canvas.drawPiece(
      f.sheet!,
      pieces[i].first,
      shift: Offset(from[i].dx * (1 - across), from[i].dy * (1 - down) - 5 * (4 * land * (1 - land))),
      turn: spins[i] * (1 - across),
      scale: lerpDouble(1.35, 1, across)!,
      opacity: (t * 5).clamp(0.0, 1.0),
    );
  }
}

void _door(Canvas canvas, IllustrationFrame f) {
  if (f.sheet == null) return;
  final open = _open(f);
  final pose = (open.clamp(0.0, 1.06) / 1.06 * (SafeArt.door.length - 1)).round();
  final scale = _pop(f);
  canvas.drawPiece(f.sheet!, SafeArt.door[pose], scale: scale, pivot: _stand);
  if (pose != 0) return; // Open, the wheel is part of the door's own pose.
  // Six grips, so a sixth of a turn looks the same again: six poses are enough to turn it for as long as we like.
  final turn = f.span(0.74, 0.87, Curves.easeInOutCubic) * 24;
  canvas.drawPiece(f.sheet!, SafeArt.wheel[turn.round() % SafeArt.wheel.length], scale: scale, pivot: _stand);
}

void _padlock(Canvas canvas, IllustrationFrame f) {
  if (f.sheet == null) return;
  final on = f.span(0.82, 0.92, Curves.easeOutBack);
  if (on <= 0) return;
  final up = 1 - f.span(0.925, 0.965, Curves.easeInQuad);
  // A tiny squeeze as it snaps shut.
  final snap = f.span(0.96, 1);
  final scale = on * (1 - 0.07 * 4 * snap * (1 - snap));
  final pivot = Offset(SafeArt.padlock.first.place.center.dx, SafeArt.padlock.first.place.bottom);
  canvas
    ..drawPiece(f.sheet!, SafeArt.shackle.first, scale: scale, pivot: pivot, shift: Offset(0, -9 * up * on))
    ..drawPiece(f.sheet!, SafeArt.padlock.first, scale: scale, pivot: pivot);
}

void _sparkles(Canvas canvas, IllustrationFrame f) {
  paintSpark(canvas, f, SafeArt.sparkGold, const Offset(22, 74), 34, 0.84);
  paintSpark(canvas, f, SafeArt.sparkMint, const Offset(262, 38), 24, 0.80, beat: -1);
  paintSpark(canvas, f, SafeArt.sparkSky, const Offset(286, 122), 17, 0.86);
}
