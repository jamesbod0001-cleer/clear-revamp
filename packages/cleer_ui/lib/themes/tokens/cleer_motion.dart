import 'package:flutter/animation.dart';

/// Cleer's one motion style: every duration and curve the app animates with.
///
/// Short moves (a press, a fade, a sheet) use [quick], [standard] and the sheet pair. The morph (petals form a ring,
/// the ring turns while the server checks, the petals merge into a badge and a tick draws itself) uses the rest.
/// Screens read these; none types its own milliseconds.
abstract final class CleerMotion {
  /// A press, a small state change.
  static const Duration quick = Duration(milliseconds: 100);

  /// A fade or a slide between two states of one screen.
  static const Duration standard = Duration(milliseconds: 200);

  /// A bottom sheet coming in and going out.
  static const Duration sheetIn = Duration(milliseconds: 250);
  static const Duration sheetOut = Duration(milliseconds: 200);

  /// All that plays when the phone asks for less motion: a cross-fade, nothing that spins, curls, shakes or slides.
  static const Duration reduced = Duration(milliseconds: 150);

  /// A loader waits this long before showing, so a fast answer never flashes one.
  static const Duration loaderDelay = Duration(milliseconds: 300);

  /// How many petals the ring has.
  static const int petals = 6;

  /// Each petal takes [petalForm] to reach the ring, the next one starting [petalStagger] after the last.
  static const Duration petalForm = Duration(milliseconds: 700);
  static const Duration petalStagger = Duration(milliseconds: 40);
  static const Curve petalCurve = Curves.easeInOutCubic;

  /// The whole ring forming: one petal's time plus the stagger of the five after it.
  static const Duration ringForm = Duration(milliseconds: 900);

  /// One full turn of the ring while the server checks.
  static const Duration ringTurn = Duration(milliseconds: 1600);

  /// A wait longer than [slowAfter] turns at [ringTurnSlow] instead. Text, buttons and Back stay as they were.
  static const Duration slowAfter = Duration(seconds: 8);
  static const Duration ringTurnSlow = Duration(milliseconds: 3200);

  /// The petals merging into one scalloped badge: a soft spring that settles just past its size and back.
  static const Duration badgeMerge = Duration(milliseconds: 450);
  static const Curve badgeMergeCurve = Cubic(0.34, 1.3, 0.64, 1);

  /// The white tick drawing itself on the badge.
  static const Duration tickDraw = Duration(milliseconds: 250);
  static const Curve tickCurve = Curves.easeOut;

  /// A badge popping in by itself on a "done" screen, with no ring before it.
  static const Duration badgePop = Duration(milliseconds: 250);
  static const Curve badgePopCurve = Curves.easeOutBack;
}
