import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/domain/services/money_check.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Asks whoever is holding the phone to prove they are the account holder: this phone's fingerprint or face, and
/// the account password when there is none, or when it is not accepted. True only when one of them passed.
Future<bool> confirmItsYou(BuildContext context, WidgetRef ref, {required String reason}) async {
  final biometrics = ref.read(biometricServiceProvider);
  if (await biometrics.isAvailable() && await biometrics.unlock(reason: reason)) return true;
  if (!context.mounted) return false;
  return await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => _PasswordCheckDialog(reason: reason)) ?? false;
}

/// The second check before paying or changing a bank. A phone that is not set to ask again goes straight through.
Future<bool> confirmMoneyMove(BuildContext context, WidgetRef ref, {required String reason}) async {
  if (!await ref.read(askBeforeMoneyProvider.future)) return true;
  if (!context.mounted) return false;
  return confirmItsYou(context, ref, reason: reason);
}

/// Stands in front of [child] (a page where money can be sent) until the second check passes, on a phone set to
/// ask again. Nothing behind it is built before then, so no payment is prepared for someone who has not been checked.
class MoneyMoveGate extends HookConsumerWidget {
  const MoneyMoveGate({super.key, required this.reason, required this.child});
  final String reason;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ask = ref.watch(askBeforeMoneyProvider);
    final passed = useState(false);
    final checking = useState(false);
    if (ask.isLoading && !ask.hasValue) {
      return const Center(child: CircularProgressIndicator(color: AppColors.brandDeep));
    }
    if (ask.value != true || passed.value) return child;

    Future<void> check() async {
      if (checking.value) return;
      checking.value = true;
      final ok = await confirmItsYou(context, ref, reason: reason);
      if (!context.mounted) return;
      checking.value = false;
      if (ok) passed.value = true;
    }

    return Material(
      key: const Key('money-check'),
      color: AppColors.background,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: const BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
                    child: const Center(child: PhosphorIcon(PhosphorIconsFill.lockSimple, size: 28, color: AppColors.brandDeep)),
                  ),
                  const Gap(16),
                  Text(tr.moneyCheckTitle, textAlign: TextAlign.center, style: context.typo.titleLarge.copyWith(color: AppColors.grey1000)),
                  const Gap(8),
                  Text(
                    tr.moneyCheckBody,
                    textAlign: TextAlign.center,
                    style: context.typo.bodyMedium.copyWith(height: 1.5, color: AppColors.grey800),
                  ),
                  const Gap(24),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton(
                      key: const Key('money-check-confirm'),
                      onPressed: checking.value ? null : check,
                      child: Text(tr.moneyCheckConfirm),
                    ),
                  ),
                  const Gap(4),
                  TextButton(
                    key: const Key('money-check-cancel'),
                    onPressed: checking.value ? null : () => Navigator.of(context).maybePop(),
                    child: Text(tr.notNow),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PasswordCheckDialog extends HookConsumerWidget {
  const _PasswordCheckDialog({required this.reason});
  final String reason;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final password = useTextEditingController(), code = useTextEditingController();
    final busy = useState(false), hidden = useState(true);
    final error = useState<String?>(null);
    useListenable(password);

    Future<void> submit() async {
      if (password.text.isEmpty || busy.value) return;
      busy.value = true;
      error.value = null;
      try {
        await ref.read(passwordCheckProvider)(password.text, code.text);
        if (context.mounted) Navigator.pop(context, true);
      } catch (e) {
        if (!context.mounted) return;
        error.value = failureText(e);
        busy.value = false;
      }
    }

    return PopScope(
      canPop: !busy.value,
      child: AlertDialog(
        key: const Key('money-check-password'),
        title: Text(reason),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr.moneyCheckPasswordBody),
              const Gap(16),
              TextField(
                key: const Key('money-check-password-field'),
                controller: password,
                obscureText: hidden.value,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: const [AutofillHints.password],
                enabled: !busy.value,
                onSubmitted: (_) => submit(),
                decoration: InputDecoration(
                  labelText: tr.password,
                  suffixIcon: IconButton(
                    onPressed: () => hidden.value = !hidden.value,
                    icon: Icon(hidden.value ? Icons.visibility : Icons.visibility_off),
                  ),
                ),
              ),
              const Gap(12),
              TextField(
                controller: code,
                enabled: !busy.value,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                decoration: InputDecoration(labelText: tr.authenticatorCodeOptional),
              ),
              if (error.value != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(error.value!, key: const Key('money-check-error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: busy.value ? null : () => Navigator.pop(context, false), child: Text(tr.cancel)),
          FilledButton(
            key: const Key('money-check-password-confirm'),
            onPressed: busy.value || password.text.isEmpty ? null : submit,
            child: busy.value
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2))
                : Text(tr.confirm),
          ),
        ],
      ),
    );
  }
}
