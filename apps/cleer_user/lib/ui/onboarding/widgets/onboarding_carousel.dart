import 'dart:async';

import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:cleer/ui/onboarding/widgets/welcome_art_header.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';

const _pageCount = 3;

class OnboardingCarousel extends HookWidget {
  const OnboardingCarousel({super.key, this.footer, this.onSlideChanged, this.leaving = false});

  final Widget? footer;

  /// Told the slide on screen whenever it changes.
  final ValueChanged<int>? onSlideChanged;

  /// Create an account was tapped: the slide text fades out and the drawing on screen flies to the sign-up page. Back
  /// from sign-up, they come back.
  final bool leaving;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final pageController = usePageController();
    final currentPage = useState<int>(0);
    final reduced = MediaQuery.disableAnimationsOf(context);

    // Where the slides are, in pages, for the art to follow the finger.
    final page = useValueNotifier<double>(0);
    useEffect(() {
      void moved() => page.value = pageController.hasClients ? pageController.page ?? 0 : 0;
      pageController.addListener(moved);
      return () => pageController.removeListener(moved);
    }, [pageController]);

    // The slides move on by themselves until someone touches them.
    final autoAdvance = useRef<Timer?>(null);
    useEffect(() {
      final timer = autoAdvance.value = Timer.periodic(const Duration(seconds: 4), (timer) {
        if (!pageController.hasClients) return;
        if (currentPage.value < _pageCount - 1) {
          pageController.animateToPage(
            currentPage.value + 1,
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeInOut,
          );
        } else {
          timer.cancel();
        }
      });
      return timer.cancel;
    }, []);

    // Each slide's art runs only while its slide is the one on screen.
    Widget art(int index) {
      final (asset, layers, story) = welcomeArt[index];
      final carried = leaving && currentPage.value == index;
      return ConstrainedBox(
        key: Key('onboarding-art-${index + 1}'),
        constraints: const BoxConstraints(maxWidth: 300, maxHeight: 300),
        child: AspectRatio(
          aspectRatio: 1,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Stays alive under the flight, so coming back does not replay the story.
              HiddenWhileCovered(
                hidden: carried,
                child: AnimatedIllustration(
                  layers: layers,
                  asset: asset,
                  active: currentPage.value == index,
                  page: page,
                  index: index,
                  buildDuration: story,
                ),
              ),
              // Only the drawing on screen flies, and only to sign-up.
              HeroMode(
                enabled: carried,
                child: Hero(
                  tag: welcomeArtHeroTag,
                  flightShuttleBuilder: WelcomeArtStill.shuttle(index),
                  child: const SizedBox.expand(),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final slides = <(String, String, String, Widget)>[
      (l10n.onboardingTitle1a, l10n.onboardingTitle1b, l10n.onboardingBody1, art(0)),
      (l10n.onboardingTitle2a, l10n.onboardingTitle2b, l10n.onboardingBody2, art(1)),
      (l10n.onboardingTitle3a, l10n.onboardingTitle3b, l10n.onboardingBody3, art(2)),
    ];
    final titleStyle = context.typo.displayMedium.copyWith(fontSize: 40, height: 1.15, letterSpacing: -0.8);

    return DecoratedBox(
      decoration: const BoxDecoration(gradient: AppColors.splashGradient),
      child: SafeArea(
        child: Column(
          children: [
            Gap(Dimens.spacing.sp24),
            Padding(
              padding: Dimens.of(context).edgeInsetsScreenHorizontal,
              child: Row(
                children: [
                  for (var i = 0; i < _pageCount; i++) ...[
                    if (i > 0) const Gap(6),
                    Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        height: 6,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(Dimens.radius.r48),
                          color: i <= currentPage.value ? AppColors.onHero : AppColors.onHeroFaint,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: Dimens.of(context).edgeInsetsScreenHorizontal,
              child: Row(
                children: [
                  Assets.icons.cleerPrimaryLogo.svg(
                    key: const Key('onboarding-logo'),
                    height: 26,
                    semanticsLabel: l10n.cleer,
                    colorFilter: const ColorFilter.mode(AppColors.onHero, BlendMode.srcIn),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => CreateAccountRoute().push(context),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(44, 44),
                      foregroundColor: AppColors.onHero,
                      textStyle: context.typo.titleSmall,
                    ),
                    child: Text(l10n.skip),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Listener(
                onPointerDown: (_) => autoAdvance.value?.cancel(),
                child: PageView.builder(
                  controller: pageController,
                  itemCount: _pageCount,
                  onPageChanged: (index) {
                    currentPage.value = index;
                    onSlideChanged?.call(index);
                  },
                  itemBuilder: (context, index) {
                    final (first, second, body, image) = slides[index];
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Column(
                        children: [
                          AnimatedOpacity(
                            key: Key('onboarding-text-${index + 1}'),
                            opacity: leaving ? 0 : 1,
                            duration: reduced ? Duration.zero : const Duration(milliseconds: 200),
                            child: Column(
                              children: [
                                Gap(Dimens.spacing.sp16),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    first,
                                    textAlign: TextAlign.center,
                                    style: titleStyle.copyWith(color: AppColors.onHero),
                                  ),
                                ),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    second,
                                    textAlign: TextAlign.center,
                                    style: titleStyle.copyWith(color: AppColors.primary),
                                  ),
                                ),
                                const Gap(14),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 310),
                                  child: Text(
                                    body,
                                    textAlign: TextAlign.center,
                                    style: context.typo.bodyLarge.copyWith(
                                      fontSize: 15,
                                      height: 1.5,
                                      fontWeight: FontWeight.w400,
                                      color: AppColors.onHeroSoft,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(child: Center(child: image)),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
            if (footer != null) ...[footer!, Gap(Dimens.spacing.sp12)],
          ],
        ),
      ),
    );
  }
}
