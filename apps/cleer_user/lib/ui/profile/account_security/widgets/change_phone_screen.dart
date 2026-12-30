import 'package:cleer/domain/providers/security_settings_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText, myStorefrontProvider;
import 'package:cleer/domain/providers/whatsapp/whatsapp_link_provider.dart' show whatsAppStatusProvider;
import 'package:cleer/ui/profile/account_security/widgets/phone_changed_sheet.dart';
import 'package:cleer_api/cleer_api.dart' show storefrontRepositoryProvider;
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/app_offline_banner_wrapper.dart';
import 'package:cleer_core/cleer_core.dart' show Storefront, nigerianPhoneValidator;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/widgets/buttons/app_back_button.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:cleer_ui/widgets/custom_text_form_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Profile → Account & Security → Change phone number. The current password first: the server then lets Cleer text a
/// code to the new number for 15 minutes, and tells the current number and email (amplify/functions/shared/
/// contact-change.ts). The sign-in service keeps the old number until the code is confirmed.
class ChangePhoneScreen extends HookConsumerWidget {
  const ChangePhoneScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final current = ref.watch(userProfileProvider).value?.phoneNumber;
    final phoneController = useTextEditingController();
    final passwordController = useTextEditingController();
    final codeController = useTextEditingController();
    final codeSent = useState(false);
    final busy = useState(false);
    final error = useState<String?>(null);
    useListenable(phoneController);
    useListenable(passwordController);
    useListenable(codeController);

    final digits = phoneController.text.replaceAll(' ', '');
    final validNumber = nigerianPhoneValidator(digits, errorRequired: 'x', errorInvalid: 'x') == null;
    final newPhone = '+234$digits';

    String messageFor(Object e) =>
        e.toString().contains('PHONE_CHANGE_NEEDS_PASSWORD') ? l10n.changePhoneApprovalExpired : failureText(e);

    Future<void> sendCode() async {
      if (busy.value) return;
      if (newPhone == current) {
        error.value = l10n.changePhoneSameNumber;
        return;
      }
      busy.value = true;
      error.value = null;
      try {
        await ref.read(securitySettingsActionsProvider).approvePhoneChange(password: passwordController.text, phone: newPhone);
        await ref.read(phoneChangeServiceProvider).request(newPhone);
        codeSent.value = true;
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.pfxPwCodeSent)));
      } catch (e) {
        error.value = messageFor(e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Future<void> resend() async {
      if (busy.value) return;
      busy.value = true;
      error.value = null;
      try {
        await ref.read(phoneChangeServiceProvider).resend();
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.pfxPwCodeSent)));
      } catch (e) {
        error.value = messageFor(e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Future<void> submit() async {
      if (busy.value) return;
      busy.value = true;
      error.value = null;
      try {
        await ref.read(phoneChangeServiceProvider).confirm(codeController.text.trim());
      } catch (_) {
        if (context.mounted) {
          error.value = tr.pfxPwCodeWrong;
          busy.value = false;
        }
        return;
      }
      // The server has moved Cleer on WhatsApp and the shop's order number with the phone (contact-change.ts
      // followPhoneChange). Read both again to show what now uses the new number. Either may be missing; the sheet copes.
      ref.invalidate(whatsAppStatusProvider);
      ref.invalidate(myStorefrontProvider);
      final waSub = ref.listenManual(whatsAppStatusProvider.future, (_, _) {});
      final shopSub = ref.listenManual(myStorefrontProvider.future, (_, _) {});
      final wa = await waSub.read().then<Map<String, dynamic>?>((v) => v, onError: (_) => null);
      final shop = await shopSub.read().then<Storefront?>((v) => v, onError: (_) => null);
      waSub.close();
      shopSub.close();
      if (!context.mounted) return;
      busy.value = false;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => PhoneChangedSheet(
          newPhone: newPhone,
          whatsappNumber: wa?['linked'] == true ? wa!['maskedNumber'] as String? : null,
          hasShop: shop != null,
          shopNumber: shop?.whatsapp,
          onUseForShop: shop == null
              ? null
              : () async {
                  final r = await ref.read(storefrontRepositoryProvider).action('update', {'whatsapp': newPhone});
                  ref.invalidate(myStorefrontProvider);
                  return r.fold((_) => true, (_) => false);
                },
        ),
      );
      if (!context.mounted) return;
      final router = GoRouter.maybeOf(context);
      if (router != null && router.canPop()) router.pop();
    }

    final canSend = validNumber && passwordController.text.isNotEmpty && !busy.value;
    final ready = codeSent.value && RegExp(r'^\d{6}$').hasMatch(codeController.text.trim()) && !busy.value;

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
              Text(l10n.changePhoneTitle),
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
                  KitNote(text: l10n.changePhoneNote, icon: PhosphorIconsFill.shieldCheck),
                  Gap(Dimens.spacing.sp20),
                  PhoneNumberTextFormField(
                    key: const ValueKey('change-phone-number'),
                    controller: phoneController,
                    labelText: l10n.changePhoneNewNumber,
                  ),
                  Gap(Dimens.spacing.sp20),
                  CustomTextFormField(
                    key: const ValueKey('change-phone-password'),
                    controller: passwordController,
                    labelText: l10n.changePhonePassword,
                    isPassword: true,
                    readOnly: codeSent.value,
                  ),
                  Gap(Dimens.spacing.sp24),
                  KitLabel(l10n.changePhoneCodeLabel),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('change-phone-code'),
                        controller: codeController,
                        enabled: codeSent.value,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                        decoration: InputDecoration(hintText: tr.pfxPwCodeHint),
                      ),
                    ),
                    const Gap(10),
                    OutlinedButton(
                      key: const ValueKey('change-phone-send'),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(88, 48)),
                      onPressed: codeSent.value ? (busy.value ? null : resend) : (canSend ? sendCode : null),
                      child: Text(codeSent.value ? tr.pfxPwResend : tr.pfxPwSend),
                    ),
                  ]),
                  if (error.value != null) ...[
                    Gap(Dimens.spacing.sp12),
                    Text(
                      error.value!,
                      key: const ValueKey('change-phone-error'),
                      style: context.typo.bodyMedium.copyWith(color: context.color.error),
                    ),
                  ],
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
                      key: const ValueKey('change-phone-submit'),
                      onPressed: ready ? submit : null,
                      child: Text(l10n.changePhoneSubmit),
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
