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

    final brand = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Assets.images.cleerAppTile.image(width: 112, height: 112, semanticLabel: tr.cleer),
        ),
        const Gap(18),
        Text(
          tr.cleer,
          key: const Key('splash-wordmark'),
          style: context.typo.headlineLarge.copyWith(fontSize: 34, height: 1.1, letterSpacing: -0.5, fontWeight: FontWeight.w700, color: AppColors.onHero),
        ),
        const Gap(18),
        Text(
          tr.splashTagline,
          textAlign: TextAlign.center,
          style: context.typo.bodyMedium.copyWith(fontSize: 15, height: 1.4, fontWeight: FontWeight.w500, color: AppColors.onSplashSoft),
        ),
      ],
    );
    final footer = Text(
      tr.splashPaymentsBy,
      textAlign: TextAlign.center,
      style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, fontWeight: FontWeight.w400, color: AppColors.onSplashFaint),
    );

    return Scaffold(
      backgroundColor: AppColors.splashBottom,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [AppColors.splashTop, AppColors.splashBottom]),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const Positioned(left: -300, top: -260, child: _Ring(560)),
            const Positioned(left: 60, bottom: -420, child: _Ring(640)),
            if (!failed) ...[
              Center(child: brand),
              Positioned(left: 24, right: 24, bottom: 44, child: footer),
            ] else
              SafeArea(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: Dimens.spacing.sp24),
                  child: Column(
                    children: [
                      Expanded(child: Center(child: SingleChildScrollView(child: brand))),
                      Text(
                        tr.startupCheckFailed,
                        textAlign: TextAlign.center,
                        style: context.typo.bodyMedium.copyWith(fontSize: 14, height: 1.5, fontWeight: FontWeight.w500, color: AppColors.onHero),
                      ),
                      Gap(Dimens.spacing.sp16),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: FilledButton(
                          onPressed: () => ref.read(authUseCaseProvider.notifier).retryStartup(),
                          style: FilledButton.styleFrom(
                            backgroundColor: context.color.primary,
                            foregroundColor: AppColors.secondary,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          child: Text(tr.tryAgain),
                        ),
                      ),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: TextButton(
                          onPressed: () => LoginRoute(redirectTo: redirectTo).go(context),
                          style: TextButton.styleFrom(foregroundColor: AppColors.onHero),
                          child: Text(tr.logIn),
                        ),
                      ),
                      Gap(Dimens.spacing.sp16),
                      footer,
                      const Gap(28),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One of the two faint rings behind the mark.
class _Ring extends StatelessWidget {
  const _Ring(this.size);
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppColors.splashRing, width: 48)),
        ),
      );
}
