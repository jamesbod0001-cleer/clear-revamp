import 'dart:async';

import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/onboarding/widgets/onboarding_screen.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/config/app_config.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key, this.redirectTo});

  /// Where a reload or direct link was heading (already checked to be an in-app path).
  final String? redirectTo;

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  Timer? _startupWatchdog;

  @override
  void initState() {
    super.initState();
    _startupWatchdog = Timer(const Duration(seconds: 15), () {
      if (!mounted) return;
      final startup = ref.read(authUseCaseProvider);
      if (!startup.isLoading) return;
      if (MediaQuery.sizeOf(context).width >= Breakpoints.tablet) {
        CreateAccountRoute().go(context);
      } else {
        OnboardingRoute().go(context);
      }
    });
  }

  @override
  void dispose() {
    _startupWatchdog?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    ref.listen(authUseCaseProvider, (previous, next) {
      if (next.isLoading) return;

      // A failed start-up check is not a sign-out: stay here and offer another try (see below).
      if (next.hasError) return;
      final authState = next.value;

      final width = MediaQuery.sizeOf(context).width;

      // Handle Success
      if (authState is SignedIn) {
        final target = widget.redirectTo;
        target != null && target.isNotEmpty
            ? context.go(target)
            : HomeRoute().go(context);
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
    if (startup.isLoading) {
      return const OnboardingScreen();
    }

    // Prototype v2: the mark on a glass tile, the two-part promise, one line under it and a short progress bar.
    final brand = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          key: const Key('splash-wordmark'),
          width: 104,
          height: 104,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.splashTile,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: AppColors.splashTileLine),
          ),
          child: Assets.icons.cleerPrimaryLogo.svg(
            width: 68,
            semanticsLabel: tr.cleer,
            colorFilter: const ColorFilter.mode(
              AppColors.onHero,
              BlendMode.srcIn,
            ),
          ),
        ),
        const Gap(18),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: '${tr.splashPay} '),
              TextSpan(
                text: tr.splashGetPaid,
                style: const TextStyle(color: AppColors.primary),
              ),
            ],
          ),
          textAlign: TextAlign.center,
          style: context.typo.headlineSmall.copyWith(
            fontSize: 24,
            height: 1.25,
            letterSpacing: -0.24,
            fontWeight: FontWeight.w600,
            color: AppColors.onHero,
          ),
        ),
        const Gap(6),
        Text(
          tr.splashTagline,
          textAlign: TextAlign.center,
          style: context.typo.bodyMedium.copyWith(
            fontSize: 14,
            height: 1.4,
            fontWeight: FontWeight.w400,
            color: AppColors.onSplashSoft,
          ),
        ),
        const Gap(32),
        const _Progress(),
      ],
    );
    final footer = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        const PhosphorIcon(
          PhosphorIconsFill.lockSimple,
          size: 14,
          color: AppColors.primary,
        ),
        const Gap(8),
        Text(
          AppConfig.brandDomain,
          style: context.typo.bodySmall.copyWith(
            fontSize: 12,
            height: 1.3,
            fontWeight: FontWeight.w400,
            color: AppColors.onSplashFaint,
          ),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: AppColors.secondary,
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: AppColors.splashGradient),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (!failed) ...[
              Center(child: brand),
              Positioned(left: 24, right: 24, bottom: 44, child: footer),
            ] else
              SafeArea(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: Dimens.spacing.sp24,
                  ),
                  child: Column(
                    children: [
                      Expanded(
                        child: Center(
                          child: SingleChildScrollView(child: brand),
                        ),
                      ),
                      Text(
                        tr.startupCheckFailed,
                        textAlign: TextAlign.center,
                        style: context.typo.bodyMedium.copyWith(
                          fontSize: 14,
                          height: 1.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.onHero,
                        ),
                      ),
                      Gap(Dimens.spacing.sp16),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: FilledButton(
                          onPressed: () => ref
                              .read(authUseCaseProvider.notifier)
                              .retryStartup(),
                          style: FilledButton.styleFrom(
                            backgroundColor: context.color.primary,
                            foregroundColor: AppColors.secondary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: Text(tr.tryAgain),
                        ),
                      ),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: TextButton(
                          onPressed: () => LoginRoute(
                            redirectTo: widget.redirectTo,
                          ).go(context),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.onHero,
                          ),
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

/// The short bar under the promise: fills once while the app starts.
class _Progress extends StatelessWidget {
  const _Progress();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        width: 72,
        height: 3,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.15, end: 1),
          duration: const Duration(milliseconds: 1400),
          curve: Curves.easeOut,
          builder: (context, v, _) => LinearProgressIndicator(
            value: v,
            backgroundColor: AppColors.onHeroFaint,
            color: AppColors.primary,
          ),
        ),
      ),
    ),
  );
}
