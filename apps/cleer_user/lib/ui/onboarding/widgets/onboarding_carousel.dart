import 'dart:async';

import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/layered_illustration.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/parcel_illustration.dart';
import 'package:cleer/ui/onboarding/widgets/illustration/photo_illustration.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';

const _pageCount = 3;

class OnboardingCarousel extends HookWidget {
  const OnboardingCarousel({super.key, this.footer});

  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final pageController = usePageController();
    final currentPage = useState<int>(0);

    useEffect(() {
      final timer = Timer.periodic(const Duration(seconds: 4), (timer) {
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

    // Slides 1 and 3 are photographs of real people that melt into the page, edge to edge, with a small drawn badge;
    // slide 2 is drawn. Each runs only while its slide is the one on screen.
    Widget photoArt(int index, AssetGenImage photo, List<IllustrationLayer> badge) => ConstrainedBox(
      key: Key('onboarding-art-${index + 1}'),
      constraints: const BoxConstraints(maxWidth: 460),
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: IllustrationPlayer(
          active: currentPage.value == index,
          builder: (context, progress, drift) => PhotoIllustration(
            photo: photo.image(fit: BoxFit.cover, excludeFromSemantics: true),
            badge: badge,
            progress: progress,
            drift: drift,
          ),
        ),
      ),
    );
    Widget drawnArt(int index, List<IllustrationLayer> layers) => ConstrainedBox(
      key: Key('onboarding-art-${index + 1}'),
      constraints: const BoxConstraints(maxWidth: 300, maxHeight: 300),
      child: AspectRatio(
        aspectRatio: 1,
        child: AnimatedIllustration(layers: layers, active: currentPage.value == index),
      ),
    );
    final slides = <(String, String, String, Widget)>[
      (
        l10n.onboardingTitle1a,
        l10n.onboardingTitle1b,
        l10n.onboardingBody1,
        photoArt(0, Assets.images.onboardingSave, lockBadgeLayers),
      ),
      (l10n.onboardingTitle2a, l10n.onboardingTitle2b, l10n.onboardingBody2, drawnArt(1, parcelLayers)),
      (
        l10n.onboardingTitle3a,
        l10n.onboardingTitle3b,
        l10n.onboardingBody3,
        photoArt(2, Assets.images.onboardingHandshake, tickBadgeLayers),
      ),
    ];
    final titleStyle = context.typo.displayMedium.copyWith(fontSize: 40, height: 1.15, letterSpacing: -0.8);

    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: AppColors.splashGradient,
      ),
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
                          color: i <= currentPage.value
                              ? AppColors.onHero
                              : AppColors.onHeroFaint,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: Dimens.of(context).edgeInsetsScreenHorizontal,
              child: Row(children: [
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
              ]),
            ),
            Expanded(
              child: PageView.builder(
                controller: pageController,
                itemCount: _pageCount,
                onPageChanged: (index) => currentPage.value = index,
                itemBuilder: (context, index) {
                  final (first, second, body, image) = slides[index];
                  // The words keep their side margins; a photograph runs the full width of the page.
                  final photo = index != 1;
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 28),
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
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: photo ? 0 : 28),
                          child: Center(child: image),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            if (footer != null) ...[footer!, Gap(Dimens.spacing.sp12)],
          ],
        ),
      ),
    );
  }
}
