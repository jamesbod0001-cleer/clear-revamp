import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class SplashScreen extends ConsumerWidget {
  const SplashScreen({super.key, this.redirectTo});

  /// Where a reload or direct link was heading (already checked to be an in-app path).
  final String? redirectTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(authUseCaseProvider, (previous, next) {
      if (next.isLoading) return;

      // A failed start-up check is not a sign-out: stay here and offer another try (see below).
      if (next.hasError) return;
      final authState = next.value;

      final width = MediaQuery.sizeOf(context).width;

      // Handle Success
      if (authState is SignedIn) {
        final target = redirectTo;
        target != null && target.isNotEmpty ? context.go(target) : HomeRoute().go(context);
        return;
      }

      if (authState is SignedOut) {
        if (width >= Breakpoints.tablet) {
          CreateAccountRoute().go(context);
        } else {
          OnboardingRoute().go(context);
        }
      }
    });

    final startup = ref.watch(authUseCaseProvider);
    final failed = startup.hasError && !startup.isLoading;

    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [AppColors.heroTop, AppColors.surfaceMuted]),
      ),
      child: Scaffold(
        backgroundColor: context.color.transparent,
        body: Column(
          mainAxisAlignment: .center,
          children: [
            Assets.icons.cleerPrimaryLogo.svg(colorFilter: const ColorFilter.mode(AppColors.secondary, BlendMode.srcIn)),
            Gap(Dimens.spacing.sp24),
            if (!failed)
              Center(child: CircularProgressIndicator(color: AppColors.secondary))
            else ...[
              Padding(
                padding: EdgeInsets.symmetric(horizontal: Dimens.spacing.sp24),
                child: Text(
                  tr.startupCheckFailed,
                  textAlign: TextAlign.center,
                  style: context.typo.bodyMedium.copyWith(color: AppColors.secondary),
                ),
              ),
              Gap(Dimens.spacing.sp16),
              FilledButton(
                onPressed: () => ref.read(authUseCaseProvider.notifier).retryStartup(),
                child: Text(tr.tryAgain),
              ),
              TextButton(
                onPressed: () => LoginRoute(redirectTo: redirectTo).go(context),
                style: TextButton.styleFrom(foregroundColor: AppColors.secondary),
                child: Text(tr.logIn),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
