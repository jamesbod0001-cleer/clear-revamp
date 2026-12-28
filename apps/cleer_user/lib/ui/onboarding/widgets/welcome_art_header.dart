import 'package:cleer/ui/core/art/art_pieces.dart';
import 'package:cleer/ui/core/art/art_sheet.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/handshake_illustration.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/parcel_illustration.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/safe_illustration.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The three welcome drawings in slide order: picture sheet, pieces, and how long the story takes.
const welcomeArt = <(String, List<IllustrationLayer>, Duration)>[
  (SafeArt.asset, safeLayers, safeStory),
  (ParcelArt.asset, parcelLayers, parcelStory),
  (HandshakeArt.asset, handshakeLayers, handshakeStory),
];

/// Joins the drawing on the welcome slide to the small one at the top of the sign-up page, so it can fly between them.
const welcomeArtHeroTag = 'welcome-art';

/// Which welcome drawing was on screen when Create an account was tapped. The sign-up page takes it once, so sign-up
/// opened any other way (Skip, a link, the login page) has no drawing.
class WelcomeArtCarried extends Notifier<int?> {
  @override
  int? build() => null;

  void carry(int? slide) => state = slide;
}

final welcomeArtCarriedProvider = NotifierProvider<WelcomeArtCarried, int?>(WelcomeArtCarried.new);

/// A welcome drawing finished and still: what flies to the sign-up page and stays there.
class WelcomeArtStill extends StatelessWidget {
  const WelcomeArtStill({super.key, required this.slide});

  final int slide;

  @override
  Widget build(BuildContext context) {
    final (asset, layers, _) = welcomeArt[slide];
    return ArtSheet(
      asset: asset,
      builder: (context, sheet) =>
          LayeredIllustration(layers: layers, sheet: sheet, progress: const AlwaysStoppedAnimation<double>(1)),
    );
  }

  /// Both ends of the flight draw this, so the drawing in the air is the same going and coming back.
  static HeroFlightShuttleBuilder shuttle(int slide) =>
      (_, _, _, _, _) => WelcomeArtStill(slide: slide);
}

/// The welcome drawing, small, at the top of the sign-up page. It is paint only: it takes no touches and screen readers
/// skip it.
class WelcomeArtHeader extends StatelessWidget {
  const WelcomeArtHeader({super.key, required this.slide});

  final int slide;

  static const double size = 72;

  @override
  Widget build(BuildContext context) => Center(
        child: SizedBox.square(
          key: const Key('signup-welcome-art'),
          dimension: size,
          child: Hero(
            tag: welcomeArtHeroTag,
            flightShuttleBuilder: WelcomeArtStill.shuttle(slide),
            child: WelcomeArtStill(slide: slide),
          ),
        ),
      );
}

/// Hides the welcome drawing while it is flying (the page is covered and [hidden] is set), keeping it alive underneath
/// so coming back does not replay its story.
class HiddenWhileCovered extends StatefulWidget {
  const HiddenWhileCovered({super.key, required this.hidden, required this.child});

  final bool hidden;
  final Widget child;

  @override
  State<HiddenWhileCovered> createState() => _HiddenWhileCoveredState();
}

class _HiddenWhileCoveredState extends State<HiddenWhileCovered> {
  Animation<double>? _cover;

  void _changed(AnimationStatus _) => setState(() {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cover = ModalRoute.of(context)?.secondaryAnimation;
    if (cover == _cover) return;
    _cover?.removeStatusListener(_changed);
    _cover = cover?..addStatusListener(_changed);
  }

  @override
  void dispose() {
    _cover?.removeStatusListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final covered = _cover != null && !_cover!.isDismissed;
    return Opacity(opacity: widget.hidden && covered ? 0 : 1, child: widget.child);
  }
}
