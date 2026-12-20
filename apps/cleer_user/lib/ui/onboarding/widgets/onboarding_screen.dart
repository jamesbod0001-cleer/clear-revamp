import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/onboarding/widgets/onboarding_carousel.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/material.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/storefront/share/phone_numbers.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:gap/gap.dart';

class OnboardingScreen extends HookConsumerWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    // Cleer's own WhatsApp number comes with the payment settings; the link shows only when it is known.
    final chat = ref.watch(paymentConfigurationProvider).value?['whatsAppChat'] as String?;
    final linkStyle = TextButton.styleFrom(foregroundColor: AppColors.onHeroSoft, textStyle: context.typo.bodySmall.copyWith(fontSize: 13, fontWeight: FontWeight.w500), minimumSize: const Size(44, 44), padding: const EdgeInsets.symmetric(horizontal: 8));

    return Scaffold(
      backgroundColor: AppColors.secondary,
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
                    foregroundColor: AppColors.onHero,
                    side: const BorderSide(color: AppColors.whiteA53),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    textStyle: context.typo.titleMedium,
                  ),
                  child: Text(l10n.iAlreadyHaveAnAccount),
                ),
              ),
              const Gap(4),
              Wrap(alignment: WrapAlignment.center, children: [
                if (chat != null)
                  TextButton.icon(
                    key: const Key('onboarding-whatsapp'),
                    style: linkStyle,
                    onPressed: () => launchUrl(waLink(chat, l10n.home2WhatsAppHello), mode: LaunchMode.externalApplication),
                    icon: const PhosphorIcon(PhosphorIconsFill.whatsappLogo, size: 16),
                    label: Text(l10n.onbUseWhatsApp),
                  ),
                TextButton.icon(
                  key: const Key('onboarding-look-around'),
                  style: linkStyle,
                  onPressed: () => const PreviewRoute().push(context),
                  icon: const PhosphorIcon(PhosphorIconsBold.eye, size: 16),
                  label: Text(l10n.onbLookAround),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
