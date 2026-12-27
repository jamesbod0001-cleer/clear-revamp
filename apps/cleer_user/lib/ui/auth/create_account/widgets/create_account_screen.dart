import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer_core/models/sign_up_result/sign_up_result.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/accept_agreement/view_model/accept_agreement_view_model.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/create_account/view_model/create_account_view_model.dart';
import 'package:cleer/ui/auth/create_account/widgets/create_account_form.dart';
import 'package:cleer/ui/auth/widgets/auth_responsive_layout.dart';
import 'package:cleer/ui/auth/verify_phone_number/models/verification_details.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer/ui/auth/widgets/invite_banner.dart';
import 'package:cleer/ui/auth/widgets/signup_step_header.dart';
import 'package:cleer/ui/onboarding/widgets/welcome_art_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class CreateAccountScreen extends HookConsumerWidget {
  const CreateAccountScreen({super.key, this.redirectTo});

  final String? redirectTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final step = useState(0);
    // The welcome drawing comes along only from Create an account on the welcome slides, and only once.
    final welcomeSlide = useMemoized(() => ref.read(welcomeArtCarriedProvider));
    useEffect(() {
      if (welcomeSlide != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(welcomeArtCarriedProvider.notifier).carry(null));
      }
      return null;
    }, const []);
    String? shortCode;
    if (redirectTo != null && redirectTo!.startsWith('/a/')) {
      shortCode = redirectTo!.split('/a/').last.split('?').first;
    }
    AgreementPreview? preview;
    if (shortCode != null) {
      preview = ref
          .watch(acceptAgreementViewModelProvider(shortCode))
          .value
          ?.agreementPreview;
    }

    ref.listen(createAccountViewModelProvider, (prev, next) {
      next.whenData((state) {
        final result = state.signUpDomainResult;
        if (result == null) return;

        result.when(
          success: () async {
            final form = ref
                .read(createAccountViewModelProvider)
                .value!
                .createAccountFormData;
            final started = await ref
                .read(authUseCaseProvider.notifier)
                .beginVerifiedRegistration(
                  '+234${form.phoneNumber.replaceAll(' ', '')}',
                );
            if (!context.mounted) return;
            if (started.isError()) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(tr.signupSessionRecovery)));
              return;
            }
            CreatePasswordRoute(
              phoneNumber: '+234${form.phoneNumber.replaceAll(' ', '')}',
              redirectTo: redirectTo,
            ).go(context);
          },
          confirmationRequired: (String destination, String deliveryMedium) {
            final formData = ref
                .read(createAccountViewModelProvider)
                .value!
                .createAccountFormData;

            final cleanDigits = formData.phoneNumber.replaceAll(' ', '');
            final fullE164Number = '+234$cleanDigits';
            final details = VerificationDetails(
              username: fullE164Number,
              destination: destination,
              deliveryMedium: deliveryMedium,
            );
            ref.read(createAccountViewModelProvider.notifier).resetResult();
            VerifyPhoneRoute(
              $extra: details,
              redirectTo: redirectTo,
            ).push(context);
          },
        );
      });
    });
    final bool viewModelsLoading = ref
        .watch(createAccountViewModelProvider)
        .isLoading;

    final bool isRedirectingOrSyncing = ref
        .watch(authUseCaseProvider)
        .maybeWhen(
          data: (state) => state is SignedIn,
          loading: () => true,
          orElse: () => false,
        );
    bool isLoading = viewModelsLoading || isRedirectingOrSyncing;

    final isDisconnected = ref
        .watch(connectionStatusProvider)
        .maybeWhen(
          data: (status) => status.isDisconnected,
          orElse: () => false,
        );

    if (isLoading) {
      return Material(child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)));
    }
    return AuthResponsiveLayout(
      child: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: Dimens.of(context).edgeInsetsScreenHorizontal,
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Gap(
                      context.isMobile
                          ? Dimens.spacing.sp16
                          : Dimens.spacing.sp56,
                    ),
                    if (welcomeSlide != null && context.isMobile) ...[
                      WelcomeArtHeader(slide: welcomeSlide),
                      Gap(Dimens.spacing.sp8),
                    ],
                    SignupStepHeader(
                      step: 1,
                      onBack: step.value == 0 ? null : () => step.value = 0,
                    ),
                    Gap(Dimens.spacing.sp20),
                    OfflineWarningBanner(isDisconnected: isDisconnected),
                    if (preview != null) ...[
                      const InviteBanner(from: null),
                      Gap(Dimens.spacing.sp16),
                    ],
                    Expanded(
                      child: CreateAccountForm(
                        redirectTo: redirectTo,
                        onStepChanged: (v) => step.value = v,
                      ),
                    ),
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
