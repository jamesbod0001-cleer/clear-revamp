import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// The intro to look-around (guest) mode. Route: PreviewRoute (/preview).
/// Nothing links here at present and the router does not list /preview as public, so a signed-out visitor is sent to
/// onboarding and a signed-in one to Home. Whether look-around mode ships again is an open product decision.
class PreviewIntroScreen extends ConsumerWidget {
  const PreviewIntroScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final points = [
      (PhosphorIconsDuotone.house, tr.yourHomeScreen, tr.seeWhatNeedsYourActionAt, context.color.primaryBlueLight, context.color.secondary),
      (PhosphorIconsDuotone.handshake, tr.sampleTransactions, tr.openOneToSeeHowEscrow, context.color.primary, context.color.green1000),
      (PhosphorIconsDuotone.clockCounterClockwise, tr.liveActivity, tr.deliveriesPaymentsAndReleases, Colors.white.withValues(alpha: .12), context.color.background),
    ];
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(image: DecorationImage(image: Assets.images.onboardingBackground.provider(), fit: BoxFit.cover)),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                IconButton(onPressed: () => context.canPop() ? context.pop() : context.go('/onboarding'), icon: PhosphorIcon(PhosphorIconsRegular.arrowLeft, color: Colors.white)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: context.color.primary.withValues(alpha: .12),
                    border: Border.all(color: context.color.primary.withValues(alpha: .25)),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(tr.noSignUpNeeded, style: context.typo.bodySmall.copyWith(color: context.color.green400, letterSpacing: 1)),
                ),
              ]),
              const Gap(36),
              Text(tr.takeALookAroundFirst, style: context.typo.headlineMedium.copyWith(color: context.color.background)),
              const Gap(12),
              Text(tr.exploreCleerWithSampleTransactionsNothing,
                  style: context.typo.bodyLarge.copyWith(color: context.color.blue200)),
              const Gap(28),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .06),
                  border: Border.all(color: context.color.blue200.withValues(alpha: .16)),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(children: [
                  for (final (i, p) in points.indexed)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        border: i == 0 ? null : Border(top: BorderSide(color: context.color.blue200.withValues(alpha: .12))),
                      ),
                      child: Row(children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(color: p.$4, borderRadius: BorderRadius.circular(12)),
                          child: Center(child: PhosphorIcon(p.$1, color: p.$5, size: 20)),
                        ),
                        const Gap(14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(p.$2, style: context.typo.titleSmall.copyWith(color: context.color.background)),
                            const Gap(2),
                            Text(p.$3, style: context.typo.bodySmall.copyWith(color: context.color.blue300)),
                          ]),
                        ),
                      ]),
                    ),
                ]),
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
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: AppColors.whiteA60)),
                onPressed: () => CreateAccountRoute().go(context),
                child: Text(tr.createAnAccount),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: context.color.primaryBlueLight),
                onPressed: () => LoginRoute().go(context),
                child: Text(tr.alreadyOnCleerLogIn),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
