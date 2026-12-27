import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cleer/ui/core/art/art_pieces.dart';
import 'package:cleer/ui/core/art/art_sheet.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/widgets.dart';

/// The pictures the Delivery page can show.
enum DeliveryPicture { shop, road, park, doorstep, opened, held, meetup, calm }

/// The picture for a delivery's real status, or null for a kind this app does not know. It never runs ahead of the
/// server: the parcel is on the road, at the door or open only when the status says so.
DeliveryPicture? deliveryPictureFor(ShipmentStatus status, DeliveryKind kind, {required bool releaseHeld}) {
  if (kind == DeliveryKind.unknown) return null;
  return switch (status) {
    ShipmentStatus.issue ||
    ShipmentStatus.failed ||
    ShipmentStatus.cancelled ||
    ShipmentStatus.returning ||
    ShipmentStatus.returned => DeliveryPicture.calm,
    ShipmentStatus.confirmed => releaseHeld ? DeliveryPicture.held : DeliveryPicture.opened,
    _ when kind == DeliveryKind.meetup => DeliveryPicture.meetup,
    ShipmentStatus.created || ShipmentStatus.booked => DeliveryPicture.shop,
    ShipmentStatus.pickedUp || ShipmentStatus.inTransit || ShipmentStatus.outForDelivery => DeliveryPicture.road,
    ShipmentStatus.atPark => DeliveryPicture.park,
    ShipmentStatus.delivered => DeliveryPicture.doorstep,
  };
}

/// How far along the road the vehicle stands, from 0 to 1. Three places for three statuses: not a map.
double _along(ShipmentStatus status) => switch (status) {
  ShipmentStatus.inTransit => 0.5,
  ShipmentStatus.outForDelivery => 1,
  _ => 0,
};

/// The picture at the top of the Delivery page's white card: the shop, the vehicle on its way, the parcel at the door,
/// then the parcel open with a tick. Decoration only: the title under it says the same in words.
class DeliveryScene extends StatefulWidget {
  const DeliveryScene({
    super.key,
    required this.status,
    required this.kind,
    required this.releaseHeld,
    this.shipmentId,
    this.opened,
    this.onOpened,
  });

  final ShipmentStatus status;
  final DeliveryKind kind;
  final bool releaseHeld;

  /// The parcel opens in front of them the first time this delivery is seen confirmed. After that it is already open.
  final String? shipmentId;

  /// With [onOpened], the deliveries already seen open, kept by the app (null while it is still being read). Without
  /// it, they are remembered until the app closes.
  final Set<String>? opened;

  /// Told the delivery whose parcel has just opened in front of them, for the app to remember.
  final ValueChanged<String>? onOpened;

  /// The drawing's own size; it scales to the width it is given.
  static const Size size = Size(360, 164);

  static final Set<String> _opened = <String>{};

  @override
  State<DeliveryScene> createState() => _DeliverySceneState();
}

class _DeliverySceneState extends State<DeliveryScene> with TickerProviderStateMixin {
  /// The old picture out and the new one in; or, on the first look, the pieces popping up.
  late final AnimationController _enter;

  /// The vehicle driving on from where it was.
  late final AnimationController _drive;

  /// The parcel opening.
  late final AnimationController _open;

  /// The engine's bob, its puffs and the clouds: three rounds of 6 seconds after each change on the road, then all is
  /// still, so a page left open costs no battery.
  late final AnimationController _life;

  _Look? _was;
  _Look? _now;
  bool _reduced = false, _started = false;

  /// The parcel is open now, but whether it was seen open before is still being read.
  bool _waiting = false;

  _Look? _look() {
    final picture = deliveryPictureFor(widget.status, widget.kind, releaseHeld: widget.releaseHeld);
    return picture == null ? null : _Look(picture, widget.kind, _along(widget.status));
  }

  @override
  void initState() {
    super.initState();
    _enter = AnimationController(vsync: this, duration: const Duration(milliseconds: 750));
    _drive = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900));
    _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));
    _life = AnimationController(vsync: this, duration: const Duration(seconds: 18));
    _now = _look();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (_reduced) _finish();
  }

  @override
  void didUpdateWidget(DeliveryScene old) {
    super.didUpdateWidget(old);
    final next = _look();
    // The saved list has been read: open the parcel now, or show it already open.
    if (_waiting && _started && !_reduced && widget.opened != null && next == _now) return _opening();
    if (next == _now) return;
    _was = _now;
    _now = next;
    if (_reduced || !_started) return;
    final sameRoad = _was?.picture == DeliveryPicture.road && next?.picture == DeliveryPicture.road;
    final sameDoor = _was?.picture == DeliveryPicture.doorstep && {DeliveryPicture.opened, DeliveryPicture.held}.contains(next?.picture);
    if (!sameRoad && !sameDoor) {
      _drive.value = 0;
      _enter.forward(from: 0);
    }
    if (next?.picture == DeliveryPicture.road) _drive.forward(from: 0);
    _opening();
    _breathe();
  }

  /// The sheet is loaded: play the first look.
  void _start() {
    if (_started || !mounted) return;
    _started = true;
    if (_reduced) return _finish();
    _enter.forward(from: 0);
    if (_now?.picture == DeliveryPicture.road) _drive.forward(from: 0);
    _opening();
    _breathe();
  }

  void _opening() {
    _waiting = false;
    final id = widget.shipmentId;
    if (_now?.picture != DeliveryPicture.opened && _now?.picture != DeliveryPicture.held) {
      _open.value = 0;
    } else if (_now?.picture == DeliveryPicture.opened && id != null && _firstLook(id) == null) {
      // Not known yet whether they have seen it open: wait for the saved list rather than open an old parcel again.
      _waiting = true;
    } else if (_now?.picture == DeliveryPicture.opened && id != null && _firstLook(id)!) {
      _remember(id);
      Future<void>.delayed(Duration(milliseconds: _enter.isAnimating ? 500 : 0), () {
        if (mounted && _now?.picture == DeliveryPicture.opened) _open.forward(from: 0);
      });
    } else {
      _open.value = 1;
    }
  }

  /// True the first time this delivery's parcel is seen open; null while the app's saved list is still being read.
  bool? _firstLook(String id) {
    if (widget.onOpened == null) return !DeliveryScene._opened.contains(id);
    final opened = widget.opened;
    return opened == null ? null : !opened.contains(id);
  }

  void _remember(String id) {
    final tell = widget.onOpened;
    if (tell == null) {
      DeliveryScene._opened.add(id);
    } else {
      // After this frame: the app's list cannot change while the page is being built.
      WidgetsBinding.instance.addPostFrameCallback((_) => tell(id));
    }
  }

  void _breathe() {
    if (_now?.picture != DeliveryPicture.road) return _life.stop();
    // Three more rounds, from the same point of the round, so nothing jumps.
    _life.forward(from: _life.isAnimating ? _life.value % (1 / 3) : 0);
  }

  void _finish() {
    for (final c in [_enter, _drive, _open]) {
      c
        ..stop()
        ..value = 1;
    }
    _life
      ..stop()
      ..value = 0;
  }

  @override
  void dispose() {
    _enter.dispose();
    _drive.dispose();
    _open.dispose();
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = _now;
    if (now == null) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: AspectRatio(
        aspectRatio: DeliveryScene.size.aspectRatio,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: ArtSheet(
            asset: DeliveryArt.asset,
            builder: (context, sheet) {
              if (sheet != null && !_started) WidgetsBinding.instance.addPostFrameCallback((_) => _start());
              return RepaintBoundary(
                child: CustomPaint(size: Size.infinite, painter: _ScenePainter(sheet, _was, now, _enter, _drive, _open, _life)),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Everything that decides which picture is drawn.
@immutable
class _Look {
  const _Look(this.picture, this.kind, this.along);
  final DeliveryPicture picture;
  final DeliveryKind kind;
  final double along;

  List<ArtPiece> get vehicle => switch (kind) {
    DeliveryKind.rider => DeliveryArt.bike,
    DeliveryKind.bus => DeliveryArt.bus,
    _ => DeliveryArt.van,
  };

  @override
  bool operator ==(Object other) => other is _Look && other.picture == picture && other.kind == kind && other.along == along;
  @override
  int get hashCode => Object.hash(picture, kind, along);
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.sheet, this.was, this.now, this.enter, this.drive, this.open, this.life)
    : super(repaint: Listenable.merge(<Listenable>[enter, drive, open, life]));

  final ui.Image? sheet;
  final _Look? was;
  final _Look now;
  final Animation<double> enter, drive, open, life;

  static const _w = 360.0, _h = 164.0;

  /// The art is seen slightly from the right, so the ground runs down to the right by this much.
  static const _slope = 0.0632;

  double _ground(double x, [double nearer = 0]) => 112 + (x - _w / 2) * _slope + nearer;

  double _part(double t, double from, double to, [Curve curve = Curves.linear]) =>
      curve.transform(((t - from) / (to - from)).clamp(0.0, 1.0).toDouble());

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas
      ..save()
      ..scale(size.width / _w, size.height / _h);
    _land(canvas);
    if (sheet != null) {
      final e = enter.value;
      final swapping = was != null && e < 1 && !_sameSet(was!, now);
      final t = swapping ? _part(e, 0, 0.8, Curves.easeInOutCubic) : 1.0;
      // The road rises into place, or sinks away, under the pictures.
      _road(canvas, ui.lerpDouble(swapping && _hasRoad(was!) ? 1 : (swapping ? 0 : (_hasRoad(now) ? 1 : 0)), _hasRoad(now) ? 1 : 0, t)!);
      if (swapping) {
        // The old picture slides out as the new one slides in behind it.
        if (t < 1) {
          canvas
            ..save()
            ..translate(-_w * t, 0);
          _picture(canvas, was!, 1, 1);
          if (was!.picture == DeliveryPicture.road) _vehicle(canvas, was!, was!.along, 1);
          canvas.restore();
        }
        canvas
          ..save()
          ..translate(_w * (1 - t), 0);
        _picture(canvas, now, 1, drive.value);
        canvas.restore();
      } else {
        _picture(canvas, now, was == null ? e : 1, drive.value);
      }
      if (now.picture == DeliveryPicture.road) {
        // On from where it was, or in from the left edge once its road is there. It never rides the sliding picture.
        final onward = was?.picture == DeliveryPicture.road;
        final move = onward ? _part(drive.value, 0, 0.8, Curves.easeInOutCubic) : _part(drive.value, 0.25, 1, Curves.easeOutCubic);
        _vehicle(canvas, now, onward ? was!.along : null, move);
      }
    }
    canvas.restore();
  }

  bool _hasRoad(_Look look) => look.picture == DeliveryPicture.road || look.picture == DeliveryPicture.park;

  bool _sameSet(_Look a, _Look b) =>
      a.picture == b.picture && a.picture == DeliveryPicture.road ||
      a.picture == DeliveryPicture.doorstep && (b.picture == DeliveryPicture.opened || b.picture == DeliveryPicture.held);

  /// Pale sky, a soft hill and the ground.
  void _land(Canvas canvas) {
    const all = Rect.fromLTWH(0, 0, _w, _h);
    canvas.drawRect(
      all,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.primaryBlueLight, AppColors.surfaceSoft],
          stops: [0, 0.8],
        ).createShader(all),
    );
    canvas
      ..drawOval(const Rect.fromLTWH(-60, 78, 260, 90), Paint()..color = AppColors.whiteA53)
      ..drawOval(const Rect.fromLTWH(150, 86, 280, 90), Paint()..color = AppColors.whiteA60);
    final ground = Path()
      ..moveTo(0, _ground(0, -8))
      ..lineTo(_w, _ground(_w, -8))
      ..lineTo(_w, _h)
      ..lineTo(0, _h)
      ..close();
    canvas.drawPath(ground, Paint()..color = AppColors.brandTint);
  }

  /// One piece standing at [x], [nearer] in front of the ground line, popping up with [t].
  void _stand(Canvas canvas, ArtPiece piece, double x, double nearer, double t, {double scale = 1, double order = 0}) {
    final on = _part(t, order * 0.12, order * 0.12 + 0.55, Curves.easeOutBack);
    if (on <= 0) return;
    canvas.drawPiece(sheet!, piece, shift: Offset(x, _ground(x, nearer)), pivot: Offset.zero, scale: scale * on);
  }

  void _cloud(Canvas canvas, double x, double y, double scale, double t) {
    final slide = life.isAnimating ? 6 * math.sin(2 * math.pi * life.value * 3) : 0.0;
    canvas.drawPiece(sheet!, DeliveryArt.cloud.first, shift: Offset(x + slide, y), pivot: Offset.zero, scale: scale, opacity: _part(t, 0, 0.5));
  }

  void _picture(Canvas canvas, _Look look, double t, double driven) {
    final art = sheet!;
    switch (look.picture) {
      case DeliveryPicture.shop:
        _cloud(canvas, 40, 26, 0.8, t);
        _cloud(canvas, 292, 34, 1, t);
        _stand(canvas, DeliveryArt.tree.first, 28, -2, t, scale: 0.95, order: 1);
        _stand(canvas, DeliveryArt.tree.first, 332, -4, t, scale: 0.8, order: 2);
        _stand(canvas, DeliveryArt.shop.first, 134, 12, t, scale: 1.13);
        _stand(canvas, DeliveryArt.parcel.first, 254, 24, t, scale: 1.02, order: 3);
      case DeliveryPicture.road:
        _cloud(canvas, 60, 28, 0.9, t);
        _cloud(canvas, 214, 20, 0.7, t);
        _stand(canvas, DeliveryArt.tree.first, 226, -5, t, scale: 0.72, order: 1);
        // A bus goes to a park, everything else to a door.
        if (look.kind == DeliveryKind.bus) {
          _stand(canvas, DeliveryArt.tree.first, 334, -4, t, scale: 0.9, order: 2);
          _stand(canvas, DeliveryArt.busStop.first, 292, 2, t, scale: 1.1);
        } else {
          _stand(canvas, DeliveryArt.house.first, 288, 2, t, scale: 0.98);
        }
      case DeliveryPicture.park:
        _cloud(canvas, 300, 28, 0.9, t);
        _stand(canvas, DeliveryArt.tree.first, 340, -5, t, scale: 0.7, order: 1);
        _stand(canvas, DeliveryArt.busStop.first, 242, 2, t, scale: 0.98, order: 1);
        _stand(canvas, look.vehicle.first, 122, 26, t, scale: 1.08);
        _stand(canvas, DeliveryArt.parcel.first, 298, 7, t, scale: 0.86, order: 3);
      case DeliveryPicture.doorstep:
        _door(canvas, t);
        _stand(canvas, DeliveryArt.parcel.first, 238, 25, t, scale: 1.18, order: 3);
      case DeliveryPicture.opened || DeliveryPicture.held:
        _door(canvas, t);
        final o = open.value;
        final last = DeliveryArt.parcel.length - 1;
        // A small hop, the flaps go a little too far, then settle.
        final hop = math.sin(math.pi * _part(o, 0, 0.22)) * 7;
        final lid = _part(o, 0.14, 0.46, Curves.easeOutQuad);
        final pose = lid < 1 ? (lid * last).round() : (o < 0.56 ? last : last - 1);
        _stand(canvas, DeliveryArt.parcel[pose], 238, 25 - hop, t, scale: 1.18, order: 3);
        final mark = look.picture == DeliveryPicture.opened ? DeliveryArt.tick.first : DeliveryArt.lock.first;
        final up = _part(o, 0.42, 0.74, Curves.easeOutBack) * _part(t, 0.3, 0.7);
        canvas.drawPiece(art, mark, shift: Offset(240, ui.lerpDouble(104, 46, up)!), pivot: Offset.zero, scale: 0.92 * up);
        if (look.picture == DeliveryPicture.opened) {
          _spark(canvas, DeliveryArt.sparkGold.first, const Offset(192, 44), 21, _part(o, 0.62, 0.84, Curves.easeOutBack));
          _spark(canvas, DeliveryArt.sparkSky.first, const Offset(292, 30), 14, _part(o, 0.70, 0.92, Curves.easeOutBack));
          _spark(canvas, DeliveryArt.sparkMint.first, const Offset(306, 66), 17, _part(o, 0.76, 1, Curves.easeOutBack));
        }
      case DeliveryPicture.meetup:
        _cloud(canvas, 66, 30, 1, t);
        _cloud(canvas, 296, 24, 0.8, t);
        _stand(canvas, DeliveryArt.tree.first, 62, -2, t, scale: 0.95, order: 2);
        _stand(canvas, DeliveryArt.tree.first, 304, -4, t, scale: 0.8, order: 3);
        _stand(canvas, DeliveryArt.people.first, 180, 22, t, scale: 1.22);
      case DeliveryPicture.calm:
        _cloud(canvas, 88, 40, 1, t);
        _cloud(canvas, 280, 32, 0.8, t);
        _stand(canvas, DeliveryArt.parcel.first, 180, 22, t, scale: 1.28);
    }
  }

  void _door(Canvas canvas, double t) {
    _cloud(canvas, 48, 34, 0.9, t);
    _stand(canvas, DeliveryArt.tree.first, 40, -2, t, scale: 0.9, order: 1);
    _stand(canvas, DeliveryArt.tree.first, 326, -4, t, scale: 0.75, order: 2);
    _stand(canvas, DeliveryArt.door.first, 138, 14, t, scale: 1.1);
  }

  void _road(Canvas canvas, double up) {
    if (up <= 0) return;
    canvas
      ..save()
      ..translate(0, 66 * (1 - up));
    final edge = Path()
      ..moveTo(0, _ground(0, 9))
      ..lineTo(_w, _ground(_w, 9))
      ..lineTo(_w, _ground(_w, 43))
      ..lineTo(0, _ground(0, 43))
      ..close();
    canvas.drawPath(edge, Paint()..color = AppColors.blue300);
    canvas.drawLine(Offset(0, _ground(0, 9)), Offset(_w, _ground(_w, 9)), Paint()..color = AppColors.white..strokeWidth = 2.5);
    final dash = Paint()
      ..color = AppColors.whiteA80
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    for (var x = 8.0; x < _w; x += 30) {
      canvas.drawLine(Offset(x, _ground(x, 32)), Offset(x + 14, _ground(x + 14, 32)), dash);
    }
    canvas.restore();
  }

  /// The vehicle of [look], [driven] of the way to its place from [from] along the road, or from off the left edge.
  void _vehicle(Canvas canvas, _Look look, double? from, double driven) {
    final vehicle = look.vehicle;
    final to = 72 + 104 * look.along;
    final x = ui.lerpDouble(from == null ? -vehicle.first.w : 72 + 104 * from, to, driven)!;
    // Five spokes, so the poses run on without a jump. The wheels stop when it does.
    final rolled = driven * 26;
    // The engine dies down over the last second.
    final engine = life.isAnimating ? ((1 - life.value) * 18).clamp(0.0, 1.0).toDouble() : 0.0;
    final bob = engine * 0.9 * math.sin(2 * math.pi * life.value * 27);
    final ground = _ground(x, 26);
    if (engine > 0) {
      // Small puffs behind it.
      final tail = vehicle.first.x + 8;
      for (var i = 0; i < 3; i++) {
        final p = (life.value * 15 + i / 3) % 1;
        canvas.drawCircle(
          Offset(x + tail - 4 - 20 * p, ground - 9 - 9 * p),
          2.2 + 4.2 * p,
          Paint()..color = AppColors.white.withValues(alpha: engine * 0.85 * (1 - p) * (p < 0.1 ? p * 10 : 1)),
        );
      }
    }
    canvas.drawPiece(sheet!, vehicle[rolled.round() % vehicle.length], shift: Offset(x, ground + bob), pivot: Offset.zero, turn: 0.004 * bob);
  }

  void _spark(Canvas canvas, ArtPiece piece, Offset at, double size, double on) {
    if (on <= 0) return;
    canvas.drawPiece(sheet!, piece, shift: at - piece.place.center, scale: size / piece.h * on, turn: (1 - on) * -0.9);
  }

  @override
  bool shouldRepaint(_ScenePainter old) => old.sheet != sheet || old.was != was || old.now != now;
}
