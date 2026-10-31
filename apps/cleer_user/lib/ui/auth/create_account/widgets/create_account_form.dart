import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/create_account/view_model/create_account_view_model.dart';
import 'package:cleer/ui/core/localization/error_messages.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:cleer_ui/widgets/form_error.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Gap 11 — one question per screen. Step A: phone. Step B: legal name (+ optional email).
/// Same view model + signUp() as before, so the verify/password steps are untouched.
/// [onStepChanged] lets CreateAccountScreen update its StepProgressIndicator (1 → 2).
class CreateAccountForm extends HookConsumerWidget {
  const CreateAccountForm({super.key, this.redirectTo, this.onStepChanged});
  final String? redirectTo;
  final ValueChanged<int>? onStepChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final vm = ref.read(createAccountViewModelProvider.notifier);
    final state = ref.watch(createAccountViewModelProvider);
    final data = state.value!.createAccountFormData;

    final step = useState(0);
    final showEmail = useState(data.email.isNotEmpty);
    final phone = useTextEditingController(text: data.phoneNumber);
    final first = useTextEditingController(text: data.firstName);
    final last = useTextEditingController(text: data.lastName);
    final email = useTextEditingController(text: data.email);
    for (final c in [phone, first, last, email]) {
      useListenable(c);
    }
    void sync() => vm.onFormChanged(data.copyWith(
          phoneNumber: phone.text, firstName: first.text, lastName: last.text, email: email.text));

    final phoneOk = context.phoneValidator()(phone.text) == null && phone.text.isNotEmpty;
    final nameOk = first.text.trim().isNotEmpty && last.text.trim().isNotEmpty;

    final title = step.value == 0 ? 'What’s your phone number?' : 'What’s your name?';
    final sub = step.value == 0
        ? 'We’ll text you a 6-digit code. Your number is how people find and pay you on Cleer.'
        : 'Use the name on your bank account. If they don’t match, payouts can fail.';

    return PopScope(
      canPop: step.value == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          step.value = 0;
          onStepChanged?.call(0);
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FormError(
            hasError: state.hasError,
            errorMessage: state.error != null ? getAuthErrorMessage(state.error as AuthFailure, context) : null,
          ),
          Text(title, style: context.typo.headlineSmall),
          const Gap(8),
          Text(sub, style: context.typo.bodyMedium.copyWith(color: context.color.grey600, fontWeight: AppFontWeights.regular)),
          const Gap(24),
          if (step.value == 0) ...[
            PhoneNumberTextFormField(controller: phone, onChanged: (_) => sync()),
            const Gap(10),
            Row(children: [
              PhosphorIcon(PhosphorIcons.lockSimple(PhosphorIconsStyle.fill), size: 13, color: context.color.green700),
              const Gap(6),
              Text('We never show your full number to other users.',
                  style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
            ]),
          ] else ...[
            CustomTextFormField(labelText: l10n.firstName, controller: first, textInputType: .name, onChanged: (_) => sync()),
            Gap(Dimens.spacing.sp20),
            CustomTextFormField(labelText: l10n.lastName, controller: last, textInputType: .name, onChanged: (_) => sync()),
            Gap(Dimens.spacing.sp16),
            if (!showEmail.value)
              TextButton.icon(
                style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 36)),
                onPressed: () => showEmail.value = true,
                icon: PhosphorIcon(PhosphorIcons.plus(PhosphorIconsStyle.bold), size: 16),
                label: const Text('Add email for receipts (optional)'),
              )
            else ...[
              CustomTextFormField(
                labelText: '${l10n.emailAddress} ${l10n.optional}',
                controller: email,
                textInputType: .emailAddress,
                validator: context.emailValidator(isRequired: false),
                onChanged: (_) => sync(),
              ),
              const Gap(4),
              Text(l10n.wellOnlyUseThisForReceiptsAndImportantUpdates,
                  style: context.typo.bodySmall.copyWith(color: context.color.grey500)),
            ],
          ],
          const Spacer(),
          PrimaryButton(
            onPressed: step.value == 0
                ? (phoneOk ? () { step.value = 1; onStepChanged?.call(1); } : null)
                : (nameOk && data.isValid ? vm.signUp : null),
            child: Text(step.value == 0 ? 'Continue' : 'Send code'),
          ),
          Gap(Dimens.spacing.sp12),
          Center(
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '${l10n.alreadyHaveAnAccount} ', style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
              TextSpan(
                text: l10n.logIn,
                style: context.typo.bodyLink.copyWith(color: context.color.blue700),
                recognizer: TapGestureRecognizer()..onTap = () => LoginRoute(redirectTo: redirectTo).pushReplacement(context),
              ),
            ])),
          ),
          Gap(Dimens.spacing.sp16),
          Text(l10n.byTappingNextYouAgreeToCleerTermsOfService,
              style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
          Gap(context.isMobile ? Dimens.spacing.sp20 : Dimens.spacing.sp32),
        ],
      ),
    );
  }
}
