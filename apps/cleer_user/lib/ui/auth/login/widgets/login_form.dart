import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer/ui/common/pickers.dart';
import 'package:cleer_core/data/countries.dart';
import 'package:cleer/ui/auth/login/utils/login_identifier.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/login/view_model/login_view_model.dart';
import 'package:cleer/ui/core/localization/error_messages.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Gap 16 — one field that auto-detects phone vs email (no toggle),
/// inline error under the password, and a biometric option when enabled.
class LoginForm extends HookConsumerWidget {
  const LoginForm({super.key, this.redirectTo});
  final String? redirectTo;

  static final _email = RegExp(r'^\S+@\S+\.\S+$');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final viewModel = ref.read(loginViewModelProvider.notifier);
    final state = ref.watch(loginViewModelProvider);
    final data = viewModel.formState.loginFormData;
    final isEmailMode = viewModel.formState.isEmailMode;
    // Quick unlock only reopens a session that is still on this device; it cannot sign anyone in.
    final bioEnabled =
        (ref.watch(biometricEnabledProvider).value ?? false) &&
        (ref.watch(authUseCaseProvider).value?.isAuthenticated ?? false);

    final idController = useTextEditingController(
      text: isEmailMode ? data.email : data.phoneNumber,
    );
    final pwController = useTextEditingController(text: data.password);
    useListenable(idController);

    final country = useState('NG');
    final selectedCountry = country.value == 'NG'
        ? const Country('NG', 'Nigeria', '+234', 'Lagos', 1)
        : countryByIso(country.value);
    final id = idController.text.replaceAll(' ', '');
    final looksEmail = _email.hasMatch(id);
    final looksPhone =
        !looksEmail && loginPhoneWithCountry(id, country.value) != null;

    void sync() {
      final wantEmail = idController.text.contains('@');
      if (wantEmail != isEmailMode) viewModel.toggleLoginMode();
      viewModel.onFormChanged(
        data.copyWith(
          email: wantEmail ? idController.text.trim() : '',
          phoneNumber: wantEmail
              ? ''
              : (loginPhoneWithCountry(idController.text, country.value) ?? ''),
          password: pwController.text,
        ),
      );
    }

    final error = state.hasError
        ? (state.error is AuthFailure
              ? getAuthErrorMessage(state.error as AuthFailure, context)
              : userErrorText(state.error!))
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(tr.phoneOrEmail, style: context.typo.labelSmall),
            ),
            if (looksEmail || looksPhone)
              Row(
                children: [
                  PhosphorIcon(
                    PhosphorIconsFill.checkCircle,
                    size: 14,
                    color: context.color.success,
                  ),
                  const Gap(4),
                  Text(
                    looksEmail ? tr.email : tr.phoneNumber8961d,
                    style: context.typo.bodySmall.copyWith(
                      color: context.color.success,
                    ),
                  ),
                ],
              ),
          ],
        ),
        const Gap(6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!idController.text.contains('@')) ...[
              SizedBox(
                height: 48,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    backgroundColor: AppColors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    side: const BorderSide(color: AppColors.outline),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () async {
                    final picked = await showCountryPicker(context, includeNigeria: true, selectedIso: country.value);
                    if (picked == null || !context.mounted) return;
                    country.value = picked.iso;
                    // Update the stored identifier immediately; the user need not
                    // edit their number again after changing country.
                    viewModel.onFormChanged(
                      data.copyWith(
                        phoneNumber:
                            loginPhoneWithCountry(
                              idController.text,
                              picked.iso,
                            ) ??
                            '',
                        password: pwController.text,
                      ),
                    );
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${selectedCountry.iso} ${selectedCountry.dial}',
                        style: context.typo.bodySmall.copyWith(
                          color: AppColors.secondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
                    ],
                  ),
                ),
              ),
              const Gap(8),
            ],
            Expanded(
              child: TextField(
                controller: idController,
                style: context.typo.bodyMedium.copyWith(
                  fontWeight: FontWeight.w400,
                ),
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [
                  AutofillHints.username,
                  AutofillHints.telephoneNumberNational,
                  AutofillHints.email,
                ],
                textInputAction: TextInputAction.next,
                autocorrect: false,
                enableSuggestions: false,
                // White fields on the log-in page (prototype v2).
                decoration: InputDecoration(
                  hintText: tr.loginIdentifierPlaceholder,
                  filled: true,
                  fillColor: AppColors.white,
                ),
                onChanged: (_) => sync(),
              ),
            ),
          ],
        ),
        const Gap(10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.public_rounded,
              color: AppColors.grey600,
              size: 16,
            ),
            const Gap(6),
            Expanded(
              child: Text(
                tr.loginInternationalHint,
                style: context.typo.bodySmall.copyWith(
                  color: AppColors.grey600,
                  fontWeight: FontWeight.w400,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ),
        Gap(Dimens.spacing.sp20),
        Text(l10n.password, style: context.typo.labelSmall),
        const Gap(6),
        CustomTextFormField(
          controller: pwController,
          isPassword: true,
          fillColor: AppColors.white,
          onChanged: (_) => sync(),
        ),
        if (error != null) ...[
          const Gap(8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PhosphorIcon(
                PhosphorIconsFill.warningCircle,
                size: 16,
                color: context.color.error,
              ),
              const Gap(6),
              Expanded(
                child: Text(
                  error,
                  style: context.typo.bodySmall.copyWith(
                    color: context.color.error,
                  ),
                ),
              ),
            ],
          ),
        ],
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            style: TextButton.styleFrom(
              minimumSize: Size.zero,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            onPressed: () => ForgotPasswordRoute().push(context),
            child: Text(l10n.forgotPasswordQuestion),
          ),
        ),
        const Gap(12),
        PrimaryButton(
          onPressed: !state.isLoading && viewModel.formState.isFormValid
              ? viewModel.login
              : null,
          child: Text(l10n.logIn),
        ),
        if (bioEnabled) ...[
          Gap(Dimens.spacing.sp10),
          Row(
            children: [
              Expanded(child: Divider(color: context.color.outline)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  tr.orWord,
                  style: context.typo.bodySmall.copyWith(
                    color: context.color.grey500,
                  ),
                ),
              ),
              Expanded(child: Divider(color: context.color.outline)),
            ],
          ),
          Gap(Dimens.spacing.sp10),
          OutlinedButton.icon(
            onPressed: () =>
                QuickUnlockRoute(redirectTo: redirectTo).go(context),
            icon: PhosphorIcon(
              PhosphorIconsBold.fingerprint,
            ),
            label: Text(
              tr.logInWithBiometrics,
              style: context.typo.bodyMedium.copyWith(
                color: AppColors.secondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
        Gap(Dimens.spacing.sp16),
        Center(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${tr.newToCleer} ',
                  style: context.typo.bodyMedium.copyWith(
                    color: context.color.grey600,
                  ),
                ),
                TextSpan(
                  text: tr.createAnAccount,
                  style: context.typo.bodyLink.copyWith(
                    color: AppColors.brandDeep,
                  ),
                  recognizer: TapGestureRecognizer()
                    ..onTap = () => CreateAccountRoute(
                      redirectTo: redirectTo,
                    ).pushReplacement(context),
                ),
              ],
            ),
          ),
        ),
        Gap(context.isMobile ? Dimens.spacing.sp20 : Dimens.spacing.sp32),
      ],
    );
  }
}
