import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/domain/services/biometric_service.dart';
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
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Gap 16 — one field that auto-detects phone vs email (no toggle),
/// inline error under the password, and a biometric option when enabled.
class LoginForm extends HookConsumerWidget {
  const LoginForm({super.key, this.redirectTo});
  final String? redirectTo;

  static final _email = RegExp(r'^\S+@\S+\.\S+$');
  static final _phone = RegExp(r'^\+?0?\d{10,13}$');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final viewModel = ref.read(loginViewModelProvider.notifier);
    final state = ref.watch(loginViewModelProvider);
    final data = state.value!.loginFormData;
    final isEmailMode = state.value!.isEmailMode;
    final bioEnabled = ref.watch(biometricEnabledProvider).value ?? false;

    final idController = useTextEditingController(text: isEmailMode ? data.email : data.phoneNumber);
    final pwController = useTextEditingController(text: data.password);
    useListenable(idController);

    final id = idController.text.replaceAll(' ', '');
    final looksEmail = _email.hasMatch(id);
    final looksPhone = _phone.hasMatch(id);

    void sync() {
      final wantEmail = idController.text.contains('@');
      if (wantEmail != isEmailMode) viewModel.toggleLoginMode();
      viewModel.onFormChanged(data.copyWith(
        email: wantEmail ? idController.text.trim() : '',
        phoneNumber: wantEmail ? '' : idController.text.trim(),
        password: pwController.text,
      ));
    }

    final error = state.hasError ? getAuthErrorMessage(state.error as AuthFailure, context) : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(child: Text(tr.phoneOrEmail, style: context.typo.labelSmall)),
          if (looksEmail || looksPhone)
            Row(children: [
              PhosphorIcon(PhosphorIcons.checkCircle(PhosphorIconsStyle.fill), size: 14, color: context.color.success),
              const Gap(4),
              Text(looksEmail ? tr.email : tr.phoneNumber8961d, style: context.typo.bodySmall.copyWith(color: context.color.success)),
            ]),
        ]),
        const Gap(6),
        TextField(
          controller: idController,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.username, AutofillHints.telephoneNumber, AutofillHints.email],
          decoration: InputDecoration(hintText: tr.t08035551234OrYouEmail),
          onChanged: (_) => sync(),
        ),
        Gap(Dimens.spacing.sp20),
        Text(l10n.password, style: context.typo.labelSmall),
        const Gap(6),
        CustomTextFormField(controller: pwController, isPassword: true, onChanged: (_) => sync()),
        if (error != null) ...[
          const Gap(8),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PhosphorIcon(PhosphorIcons.warningCircle(PhosphorIconsStyle.fill), size: 16, color: context.color.error),
            const Gap(6),
            Expanded(child: Text(error, style: context.typo.bodySmall.copyWith(color: context.color.error))),
          ]),
        ],
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(onPressed: () => ForgotPasswordRoute().push(context), child: Text('${l10n.forgotPassword}?')),
        ),
        const Spacer(),
        PrimaryButton(onPressed: state.value!.isFormValid ? viewModel.login : null, child: Text(l10n.login)),
        if (bioEnabled) ...[
          Gap(Dimens.spacing.sp10),
          Row(children: [
            Expanded(child: Divider(color: context.color.outline)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(tr.orWord, style: context.typo.bodySmall.copyWith(color: context.color.grey500)),
            ),
            Expanded(child: Divider(color: context.color.outline)),
          ]),
          Gap(Dimens.spacing.sp10),
          OutlinedButton.icon(
            onPressed: () => QuickUnlockRoute(redirectTo: redirectTo).go(context),
            icon: PhosphorIcon(PhosphorIcons.fingerprint(PhosphorIconsStyle.bold)),
            label: Text(tr.logInWithBiometrics),
          ),
        ],
        Gap(Dimens.spacing.sp16),
        Center(
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '${tr.newToCleer} ', style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
            TextSpan(
              text: tr.createAnAccount,
              style: context.typo.bodyLink.copyWith(color: context.color.blue700),
              recognizer: TapGestureRecognizer()..onTap = () => CreateAccountRoute(redirectTo: redirectTo).pushReplacement(context),
            ),
          ])),
        ),
        Gap(context.isMobile ? Dimens.spacing.sp20 : Dimens.spacing.sp32),
      ],
    );
  }
}
