import 'package:cleer/ui/auth/login/utils/login_identifier.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer_core/models/sign_in_result/sign_in_result.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/accept_agreement/view_model/accept_agreement_view_model.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/login/view_model/login_view_model.dart';
import 'package:cleer/ui/auth/login/widgets/login_form.dart';
import 'package:cleer/ui/auth/widgets/auth_responsive_layout.dart';
import 'package:cleer/ui/auth/verify_phone_number/models/verification_details.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/buttons/app_back_button.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class LoginScreen extends ConsumerWidget {
  const LoginScreen({super.key, this.redirectTo});

  final String? redirectTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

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

    String title = l10n.welcomeBack;
    String? subtitle = tr.logInWithYourPhoneNumberOrEmail;

    if (preview != null) {
      if (preview.initiatorRole == InitiatorRole.sender) {
        title = l10n.verifyYourIdentityToReceiveFunds;
        subtitle = null;
      } else {
        title = l10n.confirmYourIdentity;
        subtitle = l10n.thisHelpsUsToKeepPaymentsSecureAndCompliant;
      }
    }

    ref.listen(loginViewModelProvider, (prev, next) {
      next.whenData((state) {
        final result = state.signInDomainResult;
        if (result == null) return;

        result.maybeWhen(
          confirmationRequired: (String destination, String deliveryMedium) {
            final formData = ref
                .read(loginViewModelProvider)
                .value!
                .loginFormData;

            final loginState = next.value!;
            final identifier = normalizeLoginIdentifier(
              loginState.isEmailMode ? formData.email : formData.phoneNumber,
            );
            if (identifier == null) return;
            final details = VerificationDetails(
              username: identifier,
              destination: destination,
              deliveryMedium: deliveryMedium,
              isLoginConfirmation: true,
            );
            ref.read(loginViewModelProvider.notifier).resetResult();
            VerifyPhoneRoute(
              $extra: details,
              redirectTo: redirectTo,
            ).push(context);
          },
          // Cognito can require a reset (e.g. compromised credentials): send the user to the reset flow, not a dead end.
          resetPassword: () {
            ref.read(loginViewModelProvider.notifier).resetResult();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(tr.loginResetPasswordRequired)),
            );
            ForgotPasswordRoute().push(context);
          },
          success: () {},
          // Steps the customer app doesn't offer (MFA codes, forced new password) must not leave a silent spinner.
          orElse: () {
            ref.read(loginViewModelProvider.notifier).resetResult();
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(tr.loginStepUnsupported)));
          },
        );
      });
    });

    final bool viewModelsLoading = ref.watch(loginViewModelProvider).isLoading;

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

    return Stack(
      children: [
        AuthResponsiveLayout(
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: ListView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 24,
                  ),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: AppBackButton(
                        onPressed: context.isAtLeastTablet
                            ? () => CreateAccountRoute(
                                redirectTo: redirectTo,
                              ).pushReplacement(context)
                            : null,
                      ),
                    ),
                    const Gap(20),
                    Align(
                      alignment: Alignment.center,
                      child: Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: AppColors.successLight,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: AppColors.green200),
                        ),
                        child: const Icon(
                          Icons.lock_outline_rounded,
                          color: AppColors.success,
                          size: 28,
                        ),
                      ),
                    ),
                    const Gap(20),
                    OfflineWarningBanner(isDisconnected: isDisconnected),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: context.typo.headlineSmall.copyWith(
                        color: AppColors.secondary,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -.6,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const Gap(8),
                      Text(
                        subtitle,
                        textAlign: TextAlign.center,
                        style: context.typo.bodyMedium.copyWith(
                          color: AppColors.grey600,
                          fontWeight: FontWeight.w400,
                          height: 1.5,
                        ),
                      ),
                    ],
                    const Gap(32),
                    LoginForm(redirectTo: redirectTo),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (isLoading)
          const Positioned.fill(
            child: Material(
              color: AppColors.whiteA80,
              child: Center(child: CircularProgressIndicator(color: AppColors.secondary)),
            ),
          ),
      ],
    );
  }
}
