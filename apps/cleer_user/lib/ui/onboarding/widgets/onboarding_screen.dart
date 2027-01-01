import 'dart:async';

import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/splash/widgets/startup_brand.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/onboarding/widgets/onboarding_carousel.dart';
import 'package:cleer/ui/onboarding/widgets/welcome_art_header.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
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

/// How long, at most, this page shows the splash instead of its buttons while the start-up sign-in check runs. The
/// check can take several seconds on a slow network; after this the buttons show anyway, so a check that hangs can
/// never keep the app on the splash (the reason the router starts here and not on the splash route).
const startupHoldLimit = Duration(seconds: 10);

/// When this launch first asked to hold, and whether the limit has passed: one limit per launch, however often the page
/// is rebuilt.
DateTime? _holdStarted;
bool _holdOver = false;

/// Tests only: starts the hold limit again.
@visibleForTesting
void resetStartupHold() {
  _holdStarted = null;
  _holdOver = false;
}

class OnboardingScreen extends HookConsumerWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // While the start-up check hasn't answered, a signed-in person would see the sign-up buttons for a second before
    // the router takes them Home. Show the splash instead; a signed-out person gets the buttons as soon as the check
    // says so.
    final auth = ref.watch(authUseCaseProvider);
    final checking = auth.isLoading || auth.value == null || auth.value is Unknown;
    final started = checking ? (_holdStarted ??= DateTime.now()) : _holdStarted;
    final left = started == null ? Duration.zero : startupHoldLimit - DateTime.now().difference(started);
    final holding = checking && !_holdOver && left > Duration.zero;
    // Rebuilds once the limit is reached, to show the buttons even if the check still hasn't answered.
    final tick = useState(0);
    useEffect(() {
      if (!holding) return null;
      final timer = Timer(left, () {
        _holdOver = true;
        tick.value++;
      });
      return timer.cancel;
    }, [holding]);
    if (holding) return const StartupBrandView();
    return _OnboardingButtons();
  }
}

class _OnboardingButtons extends HookConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    // Cleer's own WhatsApp number comes with the payment settings; the link shows only when it is known.
    final chat = ref.watch(paymentConfigurationProvider).value?['whatsAppChat'] as String?;
    final slide = useRef(0);
    // Create an account was tapped: the slide text fades and the drawing flies to the sign-up page. Both come back once
    // this page is uncovered again. With reduce motion nothing moves; sign-up still shows the drawing.
    final leaving = useState(false);
    final route = ModalRoute.of(context);
    useEffect(() {
      final cover = route?.secondaryAnimation;
      void changed(AnimationStatus status) {
        if (status.isDismissed) leaving.value = false;
      }

      cover?.addStatusListener(changed);
      return () => cover?.removeStatusListener(changed);
    }, [route]);
    void createAccount() {
      ref.read(welcomeArtCarriedProvider.notifier).carry(slide.value);
      if (!MediaQuery.disableAnimationsOf(context)) leaving.value = true;
      CreateAccountRoute().push(context);
    }

    final linkStyle = TextButton.styleFrom(foregroundColor: AppColors.onHeroSoft, textStyle: context.typo.bodySmall.copyWith(fontSize: 13, fontWeight: FontWeight.w500), minimumSize: const Size(44, 44), padding: const EdgeInsets.symmetric(horizontal: 8));

    return Scaffold(
      backgroundColor: AppColors.secondary,
      body: OnboardingCarousel(
        onSlideChanged: (index) => slide.value = index,
        leaving: leaving.value,
        footer: Padding(
          padding: Dimens.of(context).edgeInsetsScreenHorizontal,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 52,
                child: PrimaryButton(
                  onPressed: createAccount,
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
