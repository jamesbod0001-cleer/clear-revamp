import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Shown after the last onboarding slide, or from "Look around without an account".
/// Route: PreviewRoute (/preview), public.
class PreviewIntroScreen extends ConsumerWidget {
  const PreviewIntroScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final points = [
      (PhosphorIcons.house(PhosphorIconsStyle.duotone), 'Your home screen', 'See what needs your action at a glance', context.color.primaryBlueLight, context.color.secondary),
      (PhosphorIcons.handshake(PhosphorIconsStyle.duotone), 'Sample transactions', 'Open one to see how escrow protects you', context.color.primary, context.color.green1000),
      (PhosphorIcons.clockCounterClockwise(PhosphorIconsStyle.duotone), 'Live activity', 'Deliveries, payments and releases', Colors.white.withValues(alpha: .12), context.color.background),
    ];
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(image: DecorationImage(image: Assets.images.onboardingBackground.provider(), fit: BoxFit.cover)),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                IconButton(onPressed: () => context.pop(), icon: PhosphorIcon(PhosphorIcons.arrowLeft(), color: Colors.white)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: context.color.primary.withValues(alpha: .12),
                    border: Border.all(color: context.color.primary.withValues(alpha: .25)),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text('NO SIGN-UP NEEDED', style: context.typo.bodySmall.copyWith(color: context.color.green400, letterSpacing: 1)),
                ),
              ]),
              const Gap(36),
              Text('Take a look\naround first.', style: context.typo.headlineMedium.copyWith(color: context.color.background)),
              const Gap(12),
              Text('Explore Cleer with sample transactions. Nothing here is real and no money moves.',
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
                icon: PhosphorIcon(PhosphorIcons.eye(PhosphorIconsStyle.bold)),
                label: const Text('Explore the app'),
              ),
              const Gap(10),
              OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: BorderSide(color: Colors.white.withValues(alpha: .35))),
                onPressed: () => CreateAccountRoute().go(context),
                child: const Text('Create an account'),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: context.color.primaryBlueLight),
                onPressed: () => LoginRoute().go(context),
                child: const Text('Already on Cleer? Log in'),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
