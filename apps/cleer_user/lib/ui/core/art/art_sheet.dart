import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// One piece of a drawing: where it sits in its picture sheet, and where it goes in the drawing.
class ArtPiece {
  const ArtPiece(this.sx, this.sy, this.sw, this.sh, this.x, this.y, this.w, this.h);

  /// In the sheet, in pixels.
  final int sx, sy, sw, sh;

  /// In the drawing, in the drawing's own units.
  final double x, y, w, h;

  Rect get source => Rect.fromLTWH(sx.toDouble(), sy.toDouble(), sw.toDouble(), sh.toDouble());
  Rect get place => Rect.fromLTWH(x, y, w, h);
}

/// Pieces of one thing in different poses (a door swinging open), shown one after another.
extension ArtPoses on List<ArtPiece> {
  /// The pose [t] of the way through, from the first (0) to the last (1).
  ArtPiece at(double t) => this[(t.clamp(0.0, 1.0) * (length - 1)).round()];
}

extension ArtCanvas on Canvas {
  /// Draws [piece] in its own place, moved by [shift], and scaled and turned about [pivot].
  void drawPiece(
    ui.Image sheet,
    ArtPiece piece, {
    Offset shift = Offset.zero,
    double scale = 1,
    double turn = 0,
    double opacity = 1,
    Offset? pivot,
  }) {
    if (opacity <= 0.004 || scale <= 0.004) return;
    final about = pivot ?? piece.place.center;
    save();
    translate(about.dx + shift.dx, about.dy + shift.dy);
    if (turn != 0) rotate(turn);
    if (scale != 1) this.scale(scale);
    translate(-about.dx, -about.dy);
    drawImageRect(
      sheet,
      piece.source,
      piece.place,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..isAntiAlias = true
        ..color = Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0)),
    );
    restore();
  }
}

/// Loads a picture sheet and hands it to [builder]: null until it is ready. The framework's image cache keeps it, so a
/// second drawing from the same sheet costs nothing.
class ArtSheet extends StatefulWidget {
  const ArtSheet({super.key, required this.asset, required this.builder});

  final String asset;
  final Widget Function(BuildContext context, ui.Image? sheet) builder;

  @override
  State<ArtSheet> createState() => _ArtSheetState();
}

class _ArtSheetState extends State<ArtSheet> {
  ImageStream? _stream;
  ImageInfo? _info;
  late final ImageStreamListener _listener = ImageStreamListener(_onImage, onError: (_, _) {});

  void _onImage(ImageInfo info, bool _) {
    setState(() {
      _info?.dispose();
      _info = info;
    });
  }

  void _resolve() {
    final stream = AssetImage(widget.asset).resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(ArtSheet old) {
    super.didUpdateWidget(old);
    if (old.asset != widget.asset) _resolve();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _info?.image);
}
