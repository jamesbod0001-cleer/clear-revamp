import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/create_account/view_model/create_account_view_model.dart';
import 'package:cleer/ui/core/localization/error_messages.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:cleer_ui/widgets/form_error.dart';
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
    final data = state.value!.createAccountFormData;
    final phone = useTextEditingController(text: data.phoneNumber);
    useListenable(phone);
    final valid = phone.text.isNotEmpty && context.phoneValidator(phone.text) == null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      FormError(hasError: state.hasError, errorMessage: state.error is AuthFailure ? getAuthErrorMessage(state.error as AuthFailure, context) : null),
      Text(tr.whatSYourPhoneNumber, style: context.typo.headlineSmall),
      const SizedBox(height: 8), Text(tr.weLlTextYouA6, style: context.typo.bodyMedium),
      const SizedBox(height: 24),
      PhoneNumberTextFormField(controller: phone, onChanged: (_) => vm.onFormChanged(data.copyWith(phoneNumber: phone.text))),
      const SizedBox(height: 12), Text(tr.signupLegalNameExplanation, style: context.typo.bodySmall),
      TextButton.icon(onPressed: () => const AbroadSignupRoute().push(context), icon: const Icon(Icons.public), label: Text(tr.liveOutsideNigeriaSignUpWithAForeignNumber)),
      const Spacer(),
      PrimaryButton(onPressed: valid && !state.isLoading ? vm.signUp : null, child: Text(tr.sendCode)),
      const SizedBox(height: 12),
      Center(child: TextButton(onPressed: () => LoginRoute(redirectTo: redirectTo).pushReplacement(context), child: Text(tr.logIn))),
      const SizedBox(height: 20),
    ]);
  }
}
