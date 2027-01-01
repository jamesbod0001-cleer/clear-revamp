import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/config/app_config.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// Prototype v2: the mark on a glass tile, the two-part promise, one line under it and a short progress bar.
class StartupBrandMark extends StatelessWidget {
  const StartupBrandMark({super.key});

  @override
  Widget build(BuildContext context) => Column(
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
          colorFilter: const ColorFilter.mode(AppColors.onHero, BlendMode.srcIn),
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
}

/// The padlock and the site's own address under the splash.
class StartupBrandFooter extends StatelessWidget {
  const StartupBrandFooter({super.key});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    mainAxisSize: MainAxisSize.min,
    children: [
      const PhosphorIcon(PhosphorIconsFill.lockSimple, size: 14, color: AppColors.primary),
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
}

/// The whole splash page: shown while the app checks whether someone is signed in, so a signed-in person goes from
/// this straight to Home and never sees the sign-up buttons first.
class StartupBrandView extends StatelessWidget {
  const StartupBrandView({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
    key: Key('startup-brand'),
    backgroundColor: AppColors.secondary,
    body: DecoratedBox(
      decoration: BoxDecoration(gradient: AppColors.splashGradient),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(child: StartupBrandMark()),
          Positioned(left: 24, right: 24, bottom: 44, child: StartupBrandFooter()),
        ],
      ),
    ),
  );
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
          builder: (context, v, _) =>
              LinearProgressIndicator(value: v, backgroundColor: AppColors.onHeroFaint, color: AppColors.primary),
        ),
      ),
    ),
  );
}
