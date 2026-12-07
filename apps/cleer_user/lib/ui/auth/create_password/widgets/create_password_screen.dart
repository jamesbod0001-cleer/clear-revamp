import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/create_password/view_model/create_password_view_model.dart';
import 'package:cleer/ui/auth/create_password/widgets/password_validation_checklist.dart';
import 'package:cleer/ui/auth/widgets/auth_responsive_layout.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/widgets/biometric_unlock_tile.dart';
import 'package:cleer/ui/auth/widgets/signup_step_header.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/gestures.dart';
import 'package:cleer_ui/widgets/form_error.dart';
import 'package:cleer/ui/core/localization/error_messages.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class CreatePasswordScreen extends HookConsumerWidget {
  const CreatePasswordScreen({
    super.key,
    required this.phoneNumber,
    this.redirectTo,
  });

  final String phoneNumber;
  final String? redirectTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TextEditingController passwordController = useTextEditingController();
    final checklistIsMet = useState(false);
    final firstName = useTextEditingController();
    final lastName = useTextEditingController();
    useListenable(firstName);
    useListenable(lastName);
    final needsName =
        (ref.watch(accountLimitProvider).value?.tier ?? KycTier.phone) ==
        KycTier.phone;
    useListenable(passwordController);

    final bool viewModelsLoading = ref
        .watch(createPasswordViewModelProvider)
        .isLoading;

    final bool isRedirectingOrSyncing = ref
        .watch(authUseCaseProvider)
        .maybeWhen(
          data: (state) => state is SignedIn && !state.requiresPasswordSetup,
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
      return Material(child: Center(child: CircularProgressIndicator(color: AppColors.secondary)));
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
                    SignupStepHeader(
                      step: 4,
                      onBack: () async {
                        final result = await ref
                            .read(authUseCaseProvider.notifier)
                            .signOut();
                        if (context.mounted && result.isSuccess())
                          LoginRoute().go(context);
                      },
                    ),
                    Gap(
                      context.isMobile
                          ? Dimens.spacing.sp24
                          : Dimens.spacing.sp52,
                    ),
                    OfflineWarningBanner(isDisconnected: isDisconnected),
                    FormError(
                      hasError: ref
                          .watch(createPasswordViewModelProvider)
                          .hasError,
                      errorMessage:
                          ref.watch(createPasswordViewModelProvider).error
                              is AuthFailure
                          ? getAuthErrorMessage(
                              ref.watch(createPasswordViewModelProvider).error
                                  as AuthFailure,
                              context,
                            )
                          : switch (ref
                              .watch(createPasswordViewModelProvider)
                              .error) {
                              null => null,
                              final error => failureText(error),
                            },
                    ),
                    Text(tr.createAPassword, style: context.typo.headlineSmall),
                    Gap(Dimens.spacing.sp8),
                    Text(
                      tr.youLlNeedItToApproveReleasesOnNewDevices,
                      style: context.typo.bodyMedium.copyWith(
                        fontWeight: AppFontWeights.regular,
                        color: context.color.grey600,
                      ),
                    ),
                    Gap(Dimens.spacing.sp32),
                    if (needsName) ...[
                      CustomTextFormField(
                        controller: firstName,
                        labelText: 'First name',
                      ),
                      const Gap(12),
                      CustomTextFormField(
                        controller: lastName,
                        labelText: 'Last name',
                      ),
                      const Gap(16),
                    ],
                    CustomTextFormField(
                      controller: passwordController,
                      labelText: tr.password,
                      isPassword: true,
                    ),
                    Gap(Dimens.spacing.sp12),
                    PasswordValidationChecklist(
                      passwordController: passwordController,
                      isPasswordValid: (valid) => checklistIsMet.value = valid,
                    ),
                    Gap(Dimens.spacing.sp16),
                    const BiometricUnlockTile(),
                    const Spacer(),
                    Gap(Dimens.spacing.sp16),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: tr.byCreatingAnAccountYouAgreeToCleerS,
                          ),
                          TextSpan(
                            text: tr.terms,
                            style: TextStyle(color: context.color.blue700),
                            recognizer: TapGestureRecognizer()
                              ..onTap = () =>
                                  PolicyRoute(docKey: 'tos').push(context),
                          ),
                          TextSpan(text: tr.andWord),
                          TextSpan(
                            text: tr.privacyPolicy,
                            style: TextStyle(color: context.color.blue700),
                            recognizer: TapGestureRecognizer()
                              ..onTap = () =>
                                  PolicyRoute(docKey: 'privacy').push(context),
                          ),
                          const TextSpan(text: '.'),
                        ],
                      ),
                      style: context.typo.bodySmall.copyWith(
                        color: context.color.grey600,
                      ),
                    ),
                    Gap(Dimens.spacing.sp12),
                    PrimaryButton(
                      onPressed:
                          checklistIsMet.value &&
                              (!needsName ||
                                  (firstName.text.trim().isNotEmpty &&
                                      lastName.text.trim().isNotEmpty))
                          ? () => ref
                                .read(createPasswordViewModelProvider.notifier)
                                .createPassword(
                                  firstName: needsName
                                      ? firstName.text.trim()
                                      : null,
                                  lastName: needsName
                                      ? lastName.text.trim()
                                      : null,
                                  phoneNumber: phoneNumber,
                                  password: passwordController.text,
                                )
                          : null,
                      child: Text(tr.createAccount),
                    ),
                    Gap(
                      context.isMobile
                          ? Dimens.spacing.sp20
                          : Dimens.spacing.sp32,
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
