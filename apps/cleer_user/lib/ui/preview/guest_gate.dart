import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Wrap any money-moving or sharing action:
///   onPressed: () => guestGuard(context, ref, () => ReleaseFundsBottomSheet.show(...))
void guestGuard(BuildContext context, WidgetRef ref, VoidCallback action) {
  if (!ref.read(guestModeProvider)) return action();
  CustomBottomSheet.show(context: context, child: const _SignUpSheet());
}

class _SignUpSheet extends ConsumerWidget {
  const _SignUpSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void leave(void Function(BuildContext) navigate) {
      ref.read(guestModeProvider.notifier).exit();
      context.pop();
      navigate(context);
    }

    return Column(mainAxisSize: MainAxisSize.min, children: [
      StatusCircleIcon(type: .secured, dimension: 72),
      const Gap(16),
      Text('Create a free account to do this', textAlign: TextAlign.center, style: context.typo.headlineSmall),
      const Gap(8),
      Text('In preview, everything is sample data. Sign up in under 2 minutes to send, request and release real money safely.',
          textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
      const Gap(24),
      FilledButton(onPressed: () => leave((c) => CreateAccountRoute().go(c)), child: const Text('Create an account')),
      const Gap(8),
      Row(spacing: 8, children: [
        Expanded(child: OutlinedButton(onPressed: () => leave((c) => LoginRoute().go(c)), child: const Text('Log in'))),
        Expanded(child: TextButton(onPressed: () => context.pop(), child: const Text('Keep exploring'))),
      ]),
      const Gap(16),
    ]);
  }
}

/// Slim bar above the NavigationBar while in preview. Add to AppNavigationShell (mobile).
class GuestBanner extends ConsumerWidget {
  const GuestBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(guestModeProvider)) return const SizedBox.shrink();
    return Material(
      color: context.color.secondary,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: context.color.primary.withValues(alpha: .14),
            child: PhosphorIcon(PhosphorIcons.eye(PhosphorIconsStyle.bold), size: 16, color: context.color.primary),
          ),
          const Gap(10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('You’re in preview', style: context.typo.titleSmall.copyWith(color: context.color.white)),
              Text('Sample data · no real money', style: context.typo.bodySmall.copyWith(color: context.color.blue300, fontSize: 11)),
            ]),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 14)),
            onPressed: () {
              ref.read(guestModeProvider.notifier).exit();
              CreateAccountRoute().go(context);
            },
            child: const Text('Sign up free'),
          ),
        ]),
      ),
    );
  }
}
