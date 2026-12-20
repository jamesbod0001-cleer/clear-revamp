import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Wrap any money-moving or sharing action:
///   onPressed: () => guestGuard(context, ref, () => ReleaseFundsBottomSheet.show(...))
void guestGuard(BuildContext context, WidgetRef ref, VoidCallback action) {
  if (!ref.read(guestModeProvider)) return action();
  CustomBottomSheet.show(context: context, scrollable: true, child: const _SignUpSheet());
}

/// [guestGuard] for places with no WidgetRef, such as a sheet's static `show`. In look-around mode it shows the
/// sign-up sheet and returns true, so the caller stops: a guest never reaches a real release, payment or cancel, which
/// would only fail at the server.
bool blockedInPreview(BuildContext context) {
  if (!ProviderScope.containerOf(context, listen: false).read(guestModeProvider)) return false;
  CustomBottomSheet.show(context: context, scrollable: true, child: const _SignUpSheet());
  return true;
}

/// Like [guestGuard], and also for a signed-out visitor on a public page (a shop, a listing): they are asked to
/// create an account or log in, and come back to [redirectTo] (the page they are on when not given) after.
void accountGuard(BuildContext context, WidgetRef ref, VoidCallback action, {String? redirectTo}) {
  if (ref.read(guestModeProvider)) return guestGuard(context, ref, action);
  if (ref.read(authUseCaseProvider).value?.isAuthenticated ?? false) return action();
  final back = redirectTo ?? GoRouter.of(context).routerDelegate.currentConfiguration.uri.toString();
  CustomBottomSheet.show(context: context, scrollable: true, child: _SignInSheet(redirectTo: back));
}

class _SignInSheet extends StatelessWidget {
  const _SignInSheet({required this.redirectTo});
  final String redirectTo;

  @override
  Widget build(BuildContext context) {
    void leave(String location) {
      final router = GoRouter.of(context);
      Navigator.of(context).pop();
      router.go(location);
    }

    return Column(mainAxisSize: MainAxisSize.min, children: [
      StatusCircleIcon(type: .secured, dimension: 72),
      const Gap(16),
      Text(tr.accountGateTitle, textAlign: TextAlign.center, style: context.typo.headlineSmall),
      const Gap(8),
      Text(tr.accountGateBody, textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
      const Gap(24),
      FilledButton(onPressed: () => leave(CreateAccountRoute(redirectTo: redirectTo).location), child: Text(tr.createAnAccount)),
      const Gap(8),
      Row(spacing: 8, children: [
        Expanded(child: OutlinedButton(onPressed: () => leave(LoginRoute(redirectTo: redirectTo).location), child: Text(tr.logIn))),
        Expanded(child: TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr.notNow))),
      ]),
      const Gap(16),
    ]);
  }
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
      Text(tr.createAFreeAccountToDo, textAlign: TextAlign.center, style: context.typo.headlineSmall),
      const Gap(8),
      Text(tr.inPreviewEverythingIsSampleData,
          textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
      const Gap(24),
      FilledButton(onPressed: () => leave((c) => CreateAccountRoute().go(c)), child: Text(tr.createAnAccount)),
      const Gap(8),
      Row(spacing: 8, children: [
        Expanded(child: OutlinedButton(onPressed: () => leave((c) => LoginRoute().go(c)), child: Text(tr.logIn))),
        Expanded(child: TextButton(onPressed: () => context.pop(), child: Text(tr.keepExploring))),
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
      color: AppColors.brandTint,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: AppColors.white,
            child: PhosphorIcon(PhosphorIconsBold.eye, size: 16, color: AppColors.brandDeep),
          ),
          const Gap(10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(tr.youReInPreview, style: context.typo.titleSmall.copyWith(color: context.color.secondary)),
              Text(tr.sampleDataNoRealMoney, style: context.typo.bodySmall.copyWith(color: AppColors.grey700, fontSize: 11)),
            ]),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 14)),
            onPressed: () {
              ref.read(guestModeProvider.notifier).exit();
              CreateAccountRoute().go(context);
            },
            child: Text(tr.signUpFree),
          ),
        ]),
      ),
    );
  }
}
