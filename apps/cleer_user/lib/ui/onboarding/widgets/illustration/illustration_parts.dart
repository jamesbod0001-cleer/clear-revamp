import 'package:cleer/ui/core/art/art_sheet.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/widgets.dart';

/// A soft light behind a drawing, so it stands off the navy. It comes up with the first piece.
void paintGlow(Canvas canvas, IllustrationFrame f, {Offset centre = const Offset(150, 150), double radius = 175}) {
  final on = f.span(0, 0.3, Curves.easeOut);
  if (on <= 0) return;
  final area = Rect.fromCircle(center: centre, radius: radius);
  canvas.drawRect(
    area,
    Paint()
      ..shader = RadialGradient(
        colors: [AppColors.primaryBlue.withValues(alpha: 0.26 * on), AppColors.primaryBlueA00],
      ).createShader(area),
  );
}

/// The shadow a drawing stands on. It shrinks a little as the drawing floats up.
void paintGround(Canvas canvas, IllustrationFrame f, Rect area) {
  final on = f.span(0, 0.2, Curves.easeOut);
  if (on <= 0) return;
  final grow = on * (1 + 0.04 * f.drift);
  canvas
    ..save()
    ..translate(area.center.dx, area.center.dy)
    ..scale(grow, grow * area.height / area.width)
    ..drawCircle(
      Offset.zero,
      area.width / 2,
      Paint()
        ..shader = RadialGradient(
          colors: [AppColors.splashEdge.withValues(alpha: 0.85), AppColors.splashEdge.withValues(alpha: 0.5), AppColors.splashEdge.withValues(alpha: 0)],
          stops: const [0, 0.55, 1],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: area.width / 2)),
    )
    ..restore();
}

/// A small sparkle at [at]: it pops in from [from], then breathes with the float.
void paintSpark(Canvas canvas, IllustrationFrame f, List<ArtPiece> spark, Offset at, double size, double from, {double beat = 1}) {
  final on = f.span(from, (from + 0.14).clamp(0.0, 1.0), Curves.easeOutBack);
  if (on <= 0 || f.sheet == null) return;
  final piece = spark.first;
  final centre = piece.place.center;
  canvas.drawPiece(f.sheet!, piece, shift: at - centre, scale: size / piece.h * on * (1 + 0.12 * beat * f.drift), turn: (1 - on) * -0.9);
}
