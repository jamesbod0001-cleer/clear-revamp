import 'package:cleer/domain/providers/security_settings_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/domain/services/device_management_service.dart';
import 'package:cleer/domain/services/money_check.dart';
import 'package:cleer/ui/auth/change_password/view_model/change_password_view_model.dart';
import 'package:cleer/ui/auth/create_password/widgets/password_validation_checklist.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/money_move_gate.dart' show confirmItsYou;
import 'package:cleer/ui/core/localization/error_messages.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/app_offline_banner_wrapper.dart';
import 'package:cleer/ui/home/home/widgets/home_returning.dart' show agoText;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/update_password_result/update_password_result.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/buttons/app_back_button.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:cleer_ui/widgets/custom_text_form_field.dart';
import 'package:cleer_ui/widgets/form_error.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Change password, as in prototype v2: the current password, a new one, and a code texted to the account's own
/// number (also emailed with "Codes when abroad" on). Then, optionally, every other device is signed out, and
/// "Require biometrics for releases" is the phone's "ask again before money moves" switch.
class ChangePasswordScreen extends HookConsumerWidget {
  const ChangePasswordScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final settings = ref.watch(securitySettingsProvider).value;
    final askAgain = ref.watch(askBeforeMoneyProvider);
    final phone = ref.watch(userProfileProvider).value?.phoneNumber;

    final oldPasswordController = useTextEditingController();
    final newPasswordController = useTextEditingController();
    final confirmNewPasswordController = useTextEditingController();
    final codeController = useTextEditingController();
    final checklistIsMet = useState(false);
    final codeSent = useState(false);
    final sending = useState(false);
    final confirming = useState(false);
    final signOutOthers = useState(true);
    final codeError = useState<String?>(null);
    useListenable(oldPasswordController);
    useListenable(newPasswordController);
    useListenable(confirmNewPasswordController);
    useListenable(codeController);

    Future<void> afterChange() async {
      final messenger = ScaffoldMessenger.maybeOf(context);
      final router = GoRouter.maybeOf(context);
      await ref.read(securitySettingsActionsProvider).passwordChanged();
      if (signOutOthers.value) {
        // Every sign-in ends at once, this phone's too (DeviceManagementService.signOutEverywhere): the person signs in
        // again with the password they have just chosen.
        try {
          await ref.read(deviceManagementServiceProvider).signOutEverywhere();
          messenger?.showSnackBar(SnackBar(content: Text(tr.pfxPwUpdatedSignedOutAll)));
          return;
        } catch (_) {
          messenger?.showSnackBar(SnackBar(content: Text(tr.pfxPwSignOutFailed)));
        }
      }
      router?.pop();
    }

    ref.listen(changePasswordViewModelProvider, (prev, next) {
      final result = next.value;
      if (result != null && result.maybeWhen(success: () => true, orElse: () => false)) afterChange();
    });

    final state = ref.watch(changePasswordViewModelProvider);
    final viewModel = ref.read(changePasswordViewModelProvider.notifier);

    if (state.isLoading || confirming.value) {
      return const Material(child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)));
    }

    Future<void> sendCode() async {
      if (sending.value) return;
      sending.value = true;
      codeError.value = null;
      try {
        await ref.read(passwordCodeServiceProvider).send();
        codeSent.value = true;
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.pfxPwCodeSent)));
      } catch (e) {
        codeError.value = failureText(e);
      } finally {
        if (context.mounted) sending.value = false;
      }
    }

    Future<void> submit() async {
      confirming.value = true;
      codeError.value = null;
      try {
        await ref.read(passwordCodeServiceProvider).confirm(codeController.text.trim());
      } catch (_) {
        if (context.mounted) {
          codeError.value = tr.pfxPwCodeWrong;
          confirming.value = false;
        }
        return;
      }
      if (!context.mounted) return;
      confirming.value = false;
      await viewModel.changePassword(oldPassword: oldPasswordController.text, newPassword: newPasswordController.text);
    }

    Future<void> setAskAgain(bool on) async {
      if (!await confirmItsYou(context, ref, reason: on ? tr.moneyCheckTurnOnReason : tr.moneyCheckTurnOffReason)) return;
      await ref.read(askBeforeMoneyProvider.notifier).set(on);
    }

    final ready = checklistIsMet.value &&
        newPasswordController.text == confirmNewPasswordController.text &&
        confirmNewPasswordController.text.isNotEmpty &&
        oldPasswordController.text.isNotEmpty &&
        codeSent.value &&
        RegExp(r'^\d{6}$').hasMatch(codeController.text.trim());

    final changed = settings?.passwordChangedAt;
    return AppOfflineBannerWrapper(
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: Dimens.padding.p18,
          titleTextStyle: context.typo.headlineSmall,
          automaticallyImplyLeading: false,
          title: Column(
            crossAxisAlignment: .start,
            children: [
              Gap(Dimens.spacing.sp12),
              AppBackButton(),
              Gap(Dimens.spacing.sp24),
              Text(l10n.changePassword),
            ],
          ),
          toolbarHeight: 102,
        ),
        body: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: Dimens.mobile.edgeInsetsScreenHorizontal.copyWith(top: Dimens.padding.p4),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  Text(
                    changed == null ? l10n.manageYourPersonalDetailsAndLoginSecurity : tr.pfxLastChanged(agoText(changed, DateTime.now())),
                    key: const ValueKey('password-last-changed'),
                    style: context.typo.bodyMedium.copyWith(fontWeight: AppFontWeights.regular, color: context.color.grey600),
                  ),
                  Gap(Dimens.spacing.sp20),
                  KitNote(text: tr.pfxPwNote(_maskPhone(phone)), icon: PhosphorIconsFill.shieldCheck),
                  Gap(Dimens.spacing.sp20),
                  FormError(
                    hasError: state.hasError,
                    errorMessage: state.error is AuthFailure ? getAuthErrorMessage(state.error as AuthFailure, context) : state.error == null ? null : failureText(state.error!),
                  ),
                  CustomTextFormField(controller: oldPasswordController, labelText: l10n.oldPassword, isPassword: true),
                  Gap(Dimens.spacing.sp20),
                  CustomTextFormField(controller: newPasswordController, labelText: l10n.newPassword, isPassword: true),
                  Gap(Dimens.spacing.sp20),
                  CustomTextFormField(
                    controller: confirmNewPasswordController,
                    labelText: l10n.confirmPassword,
                    isPassword: true,
                    validator: (value) {
                      final confirmPassword = value ?? '';
                      if (confirmPassword.isEmpty) return l10n.pleaseEnterYourPassword;
                      if (newPasswordController.text != confirmPassword) return l10n.passwordDoesNotMatch;
                      return null;
                    },
                  ),
                  Gap(Dimens.spacing.sp20),
                  PasswordValidationChecklist(
                    passwordController: newPasswordController,
                    isPasswordValid: (valid) => checklistIsMet.value = valid,
                  ),
                  Gap(Dimens.spacing.sp24),
                  // The code step: texted to the number the account already holds.
                  KitLabel(tr.pfxPwSmsCode),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('password-code'),
                        controller: codeController,
                        enabled: codeSent.value,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                        decoration: InputDecoration(hintText: tr.pfxPwCodeHint, errorText: codeError.value),
                      ),
                    ),
                    const Gap(10),
                    OutlinedButton(
                      key: const ValueKey('password-send-code'),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(88, 48)),
                      onPressed: sending.value ? null : sendCode,
                      child: Text(codeSent.value ? tr.pfxPwResend : tr.pfxPwSend),
                    ),
                  ]),
                  Gap(Dimens.spacing.sp24),
                  KitLabel(tr.pfxPwExtra),
                  KitCard(
                    child: Column(children: [
                      KitSwitchRow(
                        key: const ValueKey('password-require-biometrics'),
                        title: tr.pfxPwRequireBio,
                        subtitle: tr.pfxPwRequireBioSub,
                        value: askAgain.value ?? false,
                        onChanged: askAgain.hasValue ? setAskAgain : null,
                      ),
                      const Divider(height: 18),
                      KitSwitchRow(
                        key: const ValueKey('password-sign-out-others'),
                        title: tr.pfxPwSignOutOthers,
                        subtitle: tr.pfxPwSignOutOthersAllSub,
                        value: signOutOthers.value,
                        onChanged: (v) => signOutOthers.value = v,
                      ),
                    ]),
                  ),
                ]),
              ),
            ),
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: Dimens.mobile.edgeInsetsScreenHorizontal.copyWith(bottom: MediaQuery.of(context).padding.bottom),
                child: Column(
                  mainAxisAlignment: .end,
                  children: [
                    Gap(Dimens.spacing.sp30),
                    PrimaryButton(
                      key: const ValueKey('password-update'),
                      onPressed: ready ? submit : null,
                      child: Text(tr.pfxPwUpdate),
                    ),
                    Gap(Dimens.spacing.sp20),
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

/// +234 803 ••• 7790: enough to recognise the number, as on the prototype.
String _maskPhone(String? e164) {
  final d = (e164 ?? '').replaceAll(RegExp(r'\D'), '');
  if (d.length < 7) return tr.pfxPwYourNumber;
  if (d.startsWith('234') && d.length == 13) return '+234 ${d.substring(3, 6)} ••• ${d.substring(9)}';
  return '+${d.substring(0, d.length - 7)} ••• ${d.substring(d.length - 4)}';
}
