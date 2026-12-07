import 'package:cleer/ui/auth/widgets/sms_consent_dialog.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/create_account/view_model/create_account_view_model.dart';
import 'package:cleer/ui/core/localization/error_messages.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:cleer_ui/widgets/form_error.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Phone → OTP → provider identity/selfie → password. Names come from the identity record.
class CreateAccountForm extends HookConsumerWidget {
  const CreateAccountForm({super.key, this.redirectTo, this.onStepChanged});
  final String? redirectTo;
  final ValueChanged<int>? onStepChanged;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(createAccountViewModelProvider);
    final vm = ref.read(createAccountViewModelProvider.notifier);
    final data = vm.formState.createAccountFormData;
    final phone = useTextEditingController(text: data.phoneNumber);
    useListenable(phone);
    final valid =
        phone.text.isNotEmpty && context.phoneValidator(phone.text) == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FormError(
          hasError: state.hasError,
          errorMessage: state.error is AuthFailure
              ? getAuthErrorMessage(state.error as AuthFailure, context)
              : state.error == null
              ? null
              : userErrorText(state.error!),
        ),
        Text(tr.whatSYourPhoneNumber, style: context.typo.headlineSmall),
        const SizedBox(height: 8),
        Text(tr.weLlTextYouA6, style: context.typo.bodyMedium),
        const SizedBox(height: 24),
        PhoneNumberTextFormField(
          controller: phone,
          onChanged: (_) =>
              vm.onFormChanged(data.copyWith(phoneNumber: phone.text)),
        ),
        const SizedBox(height: 12),
        Text(tr.signupLegalNameExplanation, style: context.typo.bodySmall),
        const SizedBox(height: 24),
        Material(
          color: AppColors.successLight,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColors.green200),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => const AbroadSignupRoute().push(context),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.public_rounded,
                    color: AppColors.success,
                    size: 28,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr.internationalSignupTitle,
                          style: context.typo.titleMedium.copyWith(
                            color: AppColors.secondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          tr.internationalSignupDescription,
                          style: context.typo.bodySmall.copyWith(
                            color: AppColors.grey700,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                tr.internationalSignupAction,
                                style: context.typo.bodyMedium.copyWith(
                                  color: AppColors.success,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const Icon(
                              Icons.arrow_forward_rounded,
                              size: 20,
                              color: AppColors.success,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const Spacer(),
        PrimaryButton(
          onPressed: valid && !state.isLoading
              ? () => withSmsConsent(context, vm.signUp)
              : null,
          child: Text(tr.sendCode),
        ),
        const SizedBox(height: 12),
        Center(
          child: TextButton(
            onPressed: () =>
                LoginRoute(redirectTo: redirectTo).pushReplacement(context),
            child: Text(tr.logIn),
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }
}
