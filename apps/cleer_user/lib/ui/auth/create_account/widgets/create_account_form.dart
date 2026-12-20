import 'package:cleer_ui/icons/cleer_icons.dart';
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
        // Prototype v2: a small label, the question, one line, the number, three short promises, and one quiet row
        // for people abroad.
        Text(tr.signupKicker, style: context.typo.bodySmall.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.brandDeep)),
        const SizedBox(height: 4),
        Text(tr.whatSYourPhoneNumber, style: context.typo.headlineSmall),
        const SizedBox(height: 8),
        Text(tr.weLlTextYouA6, style: context.typo.bodyMedium),
        const SizedBox(height: 20),
        PhoneNumberTextFormField(
          controller: phone,
          onChanged: (_) =>
              vm.onFormChanged(data.copyWith(phoneNumber: phone.text)),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 14, runSpacing: 6, children: [
          for (final (icon, label) in [
            (PhosphorIconsFill.lockSimple, tr.signupEncrypted),
            (PhosphorIconsFill.eyeSlash, tr.signupNeverShown),
            (PhosphorIconsFill.checkCircle, tr.signupNoSpam),
          ])
            Row(mainAxisSize: MainAxisSize.min, children: [
              PhosphorIcon(icon, size: 14, color: AppColors.success),
              const SizedBox(width: 5),
              Text(label, style: context.typo.bodySmall.copyWith(fontSize: 12, color: AppColors.grey700)),
            ]),
        ]),
        const SizedBox(height: 20),
        Material(
          key: const Key('signup-abroad'),
          color: AppColors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: AppColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => const AbroadSignupRoute().push(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(10)),
                  child: const Center(child: PhosphorIcon(PhosphorIconsFill.globeHemisphereWest, size: 20, color: AppColors.secondary)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr.signupAbroadTitle, style: context.typo.titleSmall.copyWith(color: AppColors.secondary, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(tr.signupAbroadSub, style: context.typo.bodySmall.copyWith(fontSize: 12, color: AppColors.grey700)),
                  ]),
                ),
                const SizedBox(width: 8),
                const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey600),
              ]),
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
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '${tr.alreadyHaveAnAccount} ', style: context.typo.bodyMedium.copyWith(color: AppColors.grey700)),
              TextSpan(text: tr.logIn, style: context.typo.bodyMedium.copyWith(color: AppColors.brandDeep, fontWeight: FontWeight.w600)),
            ])),
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }
}
