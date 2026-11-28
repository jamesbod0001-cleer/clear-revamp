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
          RichText(
            text: TextSpan(
              style: context.typo.bodyMedium.copyWith(
                fontWeight: AppFontWeights.regular,
              ),
              children: [
                TextSpan(
                  text: l10n.recoveryCodeCheckInbox,
                  style: TextStyle(color: context.color.grey600),
                ),
                if (destination != null && destination.isNotEmpty) ...[
                  const TextSpan(text: ' '),
                  TextSpan(text: destination),
                ],
              ],
            ),
          ),
          Gap(Dimens.spacing.sp12),
          Text(l10n.recoveryCheckMessagesAndReturn),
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
            labelText: l10n.sixDigitsCode,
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
              onPressed: state.isLoading ? null : viewModel.moveStepBack,
              child: Text(l10n.recoveryRequestNewCode),
            ),
          ),
          Gap(Dimens.spacing.sp12),
          CustomTextFormField(
            controller: passwordController,
            readOnly: state.isLoading,
            labelText: l10n.enterNewPassword,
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
                return l10n.passwordDoesNotMatch;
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
