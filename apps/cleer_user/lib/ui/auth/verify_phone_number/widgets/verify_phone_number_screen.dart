import 'package:cleer/ui/auth/verify_phone_number/widgets/otp_help_row.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer_core/models/sign_up_result/sign_up_result.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/verify_phone_number/models/verification_details.dart';
import 'package:cleer/ui/auth/verify_phone_number/view_model/verify_phone_number_view_model.dart';
import 'package:cleer/ui/auth/widgets/auth_responsive_layout.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/code_pinput.dart';
import 'package:cleer/ui/auth/widgets/signup_step_header.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class VerifyPhoneNumberScreen extends HookConsumerWidget {
  const VerifyPhoneNumberScreen({
    super.key,
    required this.details,
    this.redirectTo,
  });
  final VerificationDetails details;
  final String? redirectTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final codeController = useTextEditingController();
    useListenable(codeController);
    final state = ref.watch(verifyPhoneNumberViewModelProvider);
    final viewmodel = ref.read(verifyPhoneNumberViewModelProvider.notifier);

    ref.listen(verifyPhoneNumberViewModelProvider, (prev, next) {
      next.whenData((signUpDomainResult) {
        if (signUpDomainResult == null) return;

        signUpDomainResult.when(
          success: () async {
            final started = await ref.read(authUseCaseProvider.notifier).beginVerifiedRegistration(details.username);
            if (!context.mounted) return;
            if (started.isError()) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.signupSessionRecovery)));
              return;
            }
            SignupVerifyIdentityRoute(redirectTo: redirectTo).go(context);
          },
          confirmationRequired: (String destination, String deliveryMedium) {
            VerifyPhoneRoute(
              $extra: details,
              redirectTo: redirectTo,
            ).push(context);
          },
        );
      });
    });

    final bool viewModelsLoading = ref
        .watch(verifyPhoneNumberViewModelProvider)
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
      return Material(child: Center(child: CircularProgressIndicator()));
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
                    const SignupStepHeader(step: 2),
                    Gap(
                      context.isMobile
                          ? Dimens.spacing.sp24
                          : Dimens.spacing.sp52,
                    ),
                    OfflineWarningBanner(isDisconnected: isDisconnected),
                    Text(
                      tr.enterTheCode,
                      style: context.typo.headlineSmall,
                    ),
                    Gap(Dimens.spacing.sp8),
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(text: tr.sentTo(details.destination)),
                        TextSpan(
                          text: tr.editNumber,
                          style: context.typo.bodyLink.copyWith(color: context.color.blue700),
                          recognizer: TapGestureRecognizer()..onTap = () => Navigator.of(context).maybePop(),
                        ),
                      ]),
                      style: context.typo.bodyMedium.copyWith(
                        fontWeight: AppFontWeights.regular,
                        color: context.color.grey600,
                      ),
                    ),
                    Gap(Dimens.spacing.sp28),
                    CodePinput(
                      controller: codeController,
                      hasError: state.hasError,
                      onCompleted: (code) {
                        if (code != null) {
                          viewmodel.verifyPhoneNumber(details.username, code);
                        }
                      },
                    ),
                    Gap(Dimens.spacing.sp20),
                    Center(
                      child: OtpHelpRow(
                        onResendSms: () async => viewmodel.resendCode(details.username),
                      ),
                    ),
                    const Spacer(),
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
