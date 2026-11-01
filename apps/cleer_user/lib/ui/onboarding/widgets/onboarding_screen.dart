import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/onboarding/widgets/onboarding_carousel.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class OnboardingScreen extends HookWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final background = context.color.background;

    return Scaffold(
      backgroundColor: context.color.secondary,
      body: OnboardingCarousel(
        footer: Padding(
          padding: Dimens.of(context).edgeInsetsScreenHorizontal,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 52,
                child: PrimaryButton(
                  onPressed: () => CreateAccountRoute().push(context),
                  child: Text(l10n.createAnAccount),
                ),
              ),
              const Gap(10),
              SizedBox(
                height: 52,
                child: OutlinedButton(
                  onPressed: () => LoginRoute().push(context),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: background,
                    side: BorderSide(color: background.withValues(alpha: .35)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    textStyle: context.typo.titleMedium,
                  ),
                  child: Text(l10n.iAlreadyHaveAnAccount),
                ),
              ),
              Gap(Dimens.spacing.sp12),
              TextButton.icon(
                onPressed: () => const PreviewRoute().push(context),
                style: TextButton.styleFrom(foregroundColor: context.color.primaryBlueLight, textStyle: context.typo.titleSmall),
                icon: PhosphorIcon(PhosphorIcons.eye(), size: 18),
                label: Text(l10n.lookAroundWithoutAnAccount),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
