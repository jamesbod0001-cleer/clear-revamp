part of 'forgot_password_screen.dart';

class _ResetPasswordStep extends HookConsumerWidget {
  const _ResetPasswordStep({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    final viewModel = ref.read(forgotPasswordViewModelProvider.notifier);
    final state = ref.watch(forgotPasswordViewModelProvider);

    final String? destination = viewModel.formState.resetPasswordDomainResult
        ?.whenOrNull(confirmationRequired: (destination, _) => destination);

    final TextEditingController codeController = useTextEditingController();
    final TextEditingController passwordController = useTextEditingController();
    final TextEditingController confirmPasswordController =
        useTextEditingController();
    final checklistIsMet = useState(false);
    useListenable(codeController);
    useListenable(passwordController);
    useListenable(confirmPasswordController);

    bool isFormValid =
        RegExp(r'^\d{6}$').hasMatch(codeController.text) &&
        (checklistIsMet.value &&
            passwordController.text == confirmPasswordController.text &&
            confirmPasswordController.text.isNotEmpty);

    return Form(
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Text(
            destination != null && destination.isNotEmpty
                ? l10n.resetCodeSentTo(destination)
                : l10n.resetCodeSentToYou,
            style: context.typo.bodyMedium.copyWith(
              fontWeight: AppFontWeights.regular,
              color: context.color.grey600,
            ),
          ),
          Gap(Dimens.spacing.sp20),
          FormError(
            hasError: state.hasError,
            errorMessage: state.error is TimeoutException
                ? l10n.recoveryConfirmTimedOut
                : state.error != null
                ? (state.error is AuthFailure
                      ? getAuthErrorMessage(state.error as AuthFailure, context)
                      : userErrorText(state.error!))
                : null,
          ),
          CustomTextFormField(
            labelText: l10n.resetCodeLabel,
            hintText: l10n.resetCodeHint,
            controller: codeController,
            readOnly: state.isLoading,
            textInputType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            validator: (code) {
              if (code == null || code.isEmpty) {
                return l10n.pleaseEnter6DigitsCode;
              }
              if (code.length != 6) {
                return l10n.enterValid6DigitsCode;
              }
              return null;
            },
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: state.isLoading
                  ? null
                  : () => unawaited(
                      viewModel.formState.isEmailMode
                          ? viewModel.requestCode()
                          : withSmsConsent(context, viewModel.requestCode),
                    ),
              child: Text(l10n.resetResendCode),
            ),
          ),
          Gap(Dimens.spacing.sp12),
          CustomTextFormField(
            controller: passwordController,
            readOnly: state.isLoading,
            labelText: l10n.resetEnterPassword,
            isPassword: true,
          ),
          Gap(Dimens.spacing.sp28),
          CustomTextFormField(
            controller: confirmPasswordController,
            readOnly: state.isLoading,
            labelText: l10n.confirmPassword,
            isPassword: true,
            validator: (value) {
              final confirmPassword = value ?? '';
              if (confirmPassword.isEmpty) {
                return l10n.pleaseEnterYourPassword;
              }
              if (passwordController.text != confirmPassword) {
                return l10n.resetPasswordsDontMatch;
              }
              return null;
            },
          ),
          Gap(Dimens.spacing.sp28),
          PasswordValidationChecklist(
            passwordController: passwordController,
            isPasswordValid: (valid) => checklistIsMet.value = valid,
          ),
          const Spacer(),
          Gap(Dimens.spacing.sp40),
          PrimaryButton(
            onPressed: isFormValid && !state.isLoading
                ? () {
                    viewModel.onFormChanged(
                      viewModel.formState.forgotPasswordFormData.copyWith(
                        code: codeController.text,
                        newPassword: passwordController.text,
                      ),
                    );
                    viewModel.resetPassword();
                  }
                : null,
            child: Text(
              state.isLoading
                  ? l10n.recoveryUpdatingPassword
                  : l10n.resetPassword,
            ),
          ),
          Gap(context.isMobile ? Dimens.spacing.sp20 : Dimens.spacing.sp32),
        ],
      ),
    );
  }
}

/// Shown once the password has been changed. "Back to log in" returns to the login screen.
class _ResetDoneStep extends StatelessWidget {
  const _ResetDoneStep({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Gap(Dimens.spacing.sp24),
        Center(
          child: Container(
            width: 96,
            height: 96,
            decoration: const BoxDecoration(
              color: AppColors.green050,
              shape: BoxShape.circle,
            ),
            child: const Center(
              child: PhosphorIcon(
                PhosphorIconsFill.checkCircle,
                size: 46,
                color: AppColors.green850,
              ),
            ),
          ),
        ),
        Gap(Dimens.spacing.sp24),
        Text(
          l10n.resetPasswordDoneTitle,
          textAlign: TextAlign.center,
          style: context.typo.headlineSmall,
        ),
        Gap(Dimens.spacing.sp8),
        Text(
          l10n.resetPasswordDoneBody,
          textAlign: TextAlign.center,
          style: context.typo.bodyMedium.copyWith(
            color: context.color.grey600,
          ),
        ),
        const Spacer(),
        Gap(Dimens.spacing.sp40),
        PrimaryButton(
          onPressed: () => context.pop(),
          child: Text(l10n.backToLogIn),
        ),
        Gap(context.isMobile ? Dimens.spacing.sp20 : Dimens.spacing.sp32),
      ],
    );
  }
}
