import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// The intro to look-around (guest) mode. Route: PreviewRoute (/preview), opened by onboarding's "Look around" button.
/// /preview is public for signed-out visitors; a signed-in user who lands here is sent to Home.
class PreviewIntroScreen extends ConsumerWidget {
  const PreviewIntroScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final points = [
      (
        PhosphorIconsDuotone.house,
        tr.yourHomeScreen,
        tr.seeWhatNeedsYourActionAt,
        context.color.primaryBlueLight,
        context.color.secondary,
      ),
      (
        PhosphorIconsDuotone.handshake,
        tr.sampleTransactions,
        tr.openOneToSeeHowEscrow,
        context.color.primary,
        context.color.green1000,
      ),
      (
        PhosphorIconsDuotone.clockCounterClockwise,
        tr.liveActivity,
        tr.deliveriesPaymentsAndReleases,
        AppColors.brandTint,
        AppColors.brandDeep,
      ),
    ];
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: AppColors.splashGradient),
        child: SafeArea(
          // Scrolls on a short screen or in landscape; on a tall one the buttons stay at the bottom.
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight - 32),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            onPressed: () => context.canPop()
                                ? context.pop()
                                : context.go('/onboarding'),
                            icon: PhosphorIcon(
                              PhosphorIconsRegular.arrowLeft,
                              color: AppColors.onHero,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.onHeroTile,
                              border: Border.all(color: AppColors.onHeroFaint),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              tr.noSignUpNeeded,
                              style: context.typo.bodySmall.copyWith(
                                color: AppColors.onHero,
                                letterSpacing: 1,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Gap(36),
                      Text(
                        tr.takeALookAroundFirst,
                        style: context.typo.headlineMedium.copyWith(
                          color: AppColors.onHero,
                        ),
                      ),
                      const Gap(12),
                      Text(
                        tr.exploreCleerWithSampleTransactionsNothing,
                        style: context.typo.bodyLarge.copyWith(
                          color: AppColors.onHeroSoft,
                        ),
                      ),
                      const Gap(28),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors.onHeroTile,
                          border: Border.all(color: AppColors.onHeroFaint),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Column(
                          children: [
                            for (final (i, p) in points.indexed)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                                decoration: BoxDecoration(
                                  border: i == 0
                                      ? null
                                      : Border(
                                          top: BorderSide(
                                            color: AppColors.onHeroFaint,
                                          ),
                                        ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: p.$4,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Center(
                                        child: PhosphorIcon(
                                          p.$1,
                                          color: p.$5,
                                          size: 20,
                                        ),
                                      ),
                                    ),
                                    const Gap(14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            p.$2,
                                            style: context.typo.titleSmall
                                                .copyWith(
                                                  color: AppColors.onHero,
                                                ),
                                          ),
                                          const Gap(2),
                                          Text(
                                            p.$3,
                                            style: context.typo.bodySmall
                                                .copyWith(
                                                  color: AppColors.onHeroSoft,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      FilledButton.icon(
                        onPressed: () {
                          ref.read(guestModeProvider.notifier).enter();
                          HomeRoute().go(context);
                        },
                        icon: PhosphorIcon(PhosphorIconsBold.eye),
                        label: Text(tr.exploreTheApp),
                      ),
                      const Gap(10),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.onHero,
                          side: const BorderSide(color: AppColors.whiteA53),
                        ),
                        onPressed: () => CreateAccountRoute().go(context),
                        child: Text(tr.createAnAccount),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.onHero,
                        ),
                        onPressed: () => LoginRoute().go(context),
                        child: Text(tr.alreadyOnCleerLogIn),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
