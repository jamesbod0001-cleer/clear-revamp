part of 'forgot_password_screen.dart';

class _RequestCodeStep extends HookConsumerWidget {
  const _RequestCodeStep({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    final viewModel = ref.read(forgotPasswordViewModelProvider.notifier);
    final state = ref.watch(forgotPasswordViewModelProvider);

    final isEmailMode = viewModel.formState.isEmailMode;

    final formData = viewModel.formState.forgotPasswordFormData;

    final usernameController = useTextEditingController();

    useEffect(() {
      usernameController.text = isEmailMode
          ? formData.email
          : formData.phoneNumber;
      return null;
    }, [isEmailMode]);

    useListenable(usernameController);
    final country = useState('NG');
    final dial = country.value == 'NG'
        ? '+234'
        : countryByIso(country.value).dial;

    bool isFormValid = isEmailMode
        ? formData.email.isValidEmailRequired
        : normalizeLoginIdentifier(formData.phoneNumber) != null;

    return Form(
      onChanged: () {
        viewModel.onFormChanged(
          ForgotPasswordFormData(
            phoneNumber: isEmailMode
                ? ''
                : (loginPhoneWithCountry(
                        usernameController.text,
                        country.value,
                      ) ??
                      ''),
            email: isEmailMode ? usernameController.text : '',
          ),
        );
      },
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Text(
            l10n.forgotPasswordIntroConfirmed,
            style: context.typo.bodyMedium.copyWith(
              fontWeight: AppFontWeights.regular,
              color: context.color.grey600,
            ),
          ),
          Gap(Dimens.spacing.sp32),
          FormError(
            hasError: state.hasError,
            errorMessage: state.error is TimeoutException
                ? l10n.recoveryRequestTimedOut
                : state.error != null
                ? (state.error is AuthFailure
                      ? getAuthErrorMessage(
                          state.error as AuthFailure,
                          context,
                          requestingRecoveryCode: true,
                        )
                      : userErrorText(state.error!))
                : null,
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: isEmailMode
                ? CustomTextFormField(
                    key: const ValueKey('email_field'),
                    labelText: l10n.forgotEmailAddressLabel,
                    hintText: l10n.forgotEmailAddressHint,
                    controller: usernameController,
                    readOnly: state.isLoading,
                    textInputType: .emailAddress,
                    validator: context.emailValidator(),
                  )
                : Row(
                    children: [
                      SizedBox(
                        height: 48,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          onPressed: state.isLoading
                              ? null
                              : () async {
                                  final picked = await showCountryPicker(
                                    context,
                                    includeNigeria: true,
                                  );
                                  if (picked == null || !context.mounted) {
                                  return;
                                }
                                  country.value = picked.iso;
                                  viewModel.onFormChanged(
                                    formData.copyWith(
                                      phoneNumber:
                                          loginPhoneWithCountry(
                                            usernameController.text,
                                            picked.iso,
                                          ) ??
                                          '',
                                    ),
                                  );
                                },
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('${country.value} $dial'),
                              const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 18,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Gap(8),
                      Expanded(
                        child: CustomTextFormField(
                          key: const ValueKey('phone_field'),
                          labelText: country.value == 'NG'
                              ? l10n.forgotPhoneLabelNigeria
                              : null,
                          hintText: l10n.forgotPhoneHint,
                          controller: usernameController,
                          readOnly: state.isLoading,
                          textInputType: TextInputType.phone,
                        ),
                      ),
                    ],
                  ),
          ),
          if (!isEmailMode && country.value == 'NG') ...[
            Gap(Dimens.spacing.sp6),
            Text(
              l10n.forgotPhoneHelper,
              style: context.typo.bodySmall.copyWith(
                color: context.color.grey600,
              ),
            ),
          ],
          Gap(Dimens.spacing.sp12),
          Align(
            alignment: Alignment.centerLeft,
            child: GestureDetector(
              onTap: state.isLoading
                  ? null
                  : () {
                      usernameController.clear();
                      viewModel.toggleIsEmailMode();
                    },
              child: Text(
                isEmailMode ? l10n.usePhoneInstead : l10n.useEmailInstead,
                style: context.typo.bodyLink,
              ),
            ),
          ),
          if (state.error is TimeoutException)
            TextButton(
              onPressed: viewModel.enterExistingCode,
              child: Text(l10n.recoveryHaveCode),
            ),
          Gap(Dimens.spacing.sp12),
          // What changes after a reset, said before the code is sent rather than at the first release.
          KitNote(
            key: const Key('forgot-release-note'),
            icon: PhosphorIconsFill.lockSimple,
            text: l10n.forgotPasswordReleaseNote(
              CleerRules.passwordResetReleaseWait.inHours,
            ),
          ),
          const Spacer(),
          Gap(Dimens.spacing.sp35),
          PrimaryButton(
            onPressed: isFormValid && !state.isLoading
                ? () async {
                    if (isEmailMode) {
                      await viewModel.requestCode();
                    } else {
                      await withSmsConsent(context, viewModel.requestCode);
                    }
                  }
                : null,
            child: Text(
              state.isLoading ? l10n.recoveryRequestingCode : l10n.sendCode,
            ),
          ),
          Gap(Dimens.spacing.sp8),
          SizedBox(
            height: 48,
            child: TextButton(
              key: const Key('forgot-back-to-log-in'),
              style: TextButton.styleFrom(foregroundColor: AppColors.brand),
              onPressed: state.isLoading
                  ? null
                  : () => Navigator.of(context).maybePop(),
              child: Text(l10n.backToLogIn),
            ),
          ),
          Gap(context.isMobile ? Dimens.spacing.sp20 : Dimens.spacing.sp32),
        ],
      ),
    );
  }
}
