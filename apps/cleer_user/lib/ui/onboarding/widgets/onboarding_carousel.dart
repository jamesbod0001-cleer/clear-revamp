import 'dart:async';

import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/generated/assets.gen.dart' as ui_assets;
import 'package:cleer_ui/themes/dimensions.dart';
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

    final slides = [
      (l10n.onboardingTitle1a, l10n.onboardingTitle1b, l10n.onboardingBody1, Assets.images.safeClose.image(width: 300)),
      (
        l10n.onboardingTitle2a,
        l10n.onboardingTitle2b,
        l10n.onboardingBody2,
        ui_assets.Assets.images.shield.image(width: 180),
      ),
      (
        l10n.onboardingTitle3a,
        l10n.onboardingTitle3b,
        l10n.onboardingBody3,
        ui_assets.Assets.images.handshake.image(width: 280),
      ),
    ];
    final titleStyle = context.typo.displayMedium.copyWith(fontSize: 40, height: 1.15, letterSpacing: -0.8);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.color.secondary,
        image: DecorationImage(image: Assets.images.onboardingBackground.provider(), fit: BoxFit.cover),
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
                              ? context.color.primaryBlue
                              : context.color.primaryBlue.withValues(alpha: .35),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: Dimens.of(context).edgeInsetsScreenHorizontal,
                child: TextButton(
                  onPressed: () => const PreviewRoute().push(context),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 44),
                    foregroundColor: context.color.primaryBlueLight,
                    textStyle: context.typo.titleSmall,
                  ),
                  child: Text(l10n.skip),
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: pageController,
                itemCount: _pageCount,
                onPageChanged: (index) => currentPage.value = index,
                itemBuilder: (context, index) {
                  final (first, second, body, image) = slides[index];
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      children: [
                        Gap(Dimens.spacing.sp16),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            first,
                            textAlign: TextAlign.center,
                            style: titleStyle.copyWith(color: context.color.background),
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            second,
                            textAlign: TextAlign.center,
                            style: titleStyle.copyWith(color: context.color.primary),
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
                              color: context.color.outline,
                            ),
                          ),
                        ),
                        Expanded(child: Center(child: image)),
                      ],
                    ),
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
