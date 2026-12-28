import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/ui/agreements/agreement_details/view_model/release_funds_view_model.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

Future<bool> confirmReleaseAuthentication(BuildContext context, WidgetRef ref, String agreementId, {String? milestoneId}) async {
  final biometrics = ref.read(biometricServiceProvider);
  if (await biometrics.isAvailable() && !await biometrics.unlock(reason: tr.confirmReleaseIdentity)) return false;
  if (!context.mounted) return false;
  return await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => _ReleaseAuthDialog(agreementId: agreementId, milestoneId: milestoneId)) ?? false;
}

/// Asks for the password a release needs and hands it back, for releases that go through another action
/// ("I received it" on the delivery page). Null when the person cancels.
Future<String?> askReleasePassword(BuildContext context, WidgetRef ref) async {
  final biometrics = ref.read(biometricServiceProvider);
  if (await biometrics.isAvailable() && !await biometrics.unlock(reason: tr.confirmReleaseIdentity)) return null;
  if (!context.mounted) return null;
  return showDialog<String>(context: context, barrierDismissible: false, builder: (_) => const _ReleasePasswordDialog());
}

class _ReleasePasswordDialog extends HookWidget {
  const _ReleasePasswordDialog();
  @override
  Widget build(BuildContext context) {
    final password = useTextEditingController();
    final hidden = useState(true);
    void done() { if (password.text.isNotEmpty) Navigator.pop(context, password.text); }
    return AlertDialog(
      title: Text(tr.confirmReleaseIdentity),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr.releaseAuthenticationExplanation),
        const SizedBox(height: 16),
        TextField(key: const ValueKey('releasePassword'), controller: password, obscureText: hidden.value, autofocus: true, autocorrect: false, enableSuggestions: false,
          autofillHints: const [AutofillHints.password], onSubmitted: (_) => done(),
          decoration: InputDecoration(labelText: tr.password, suffixIcon: IconButton(onPressed: () => hidden.value = !hidden.value, icon: Icon(hidden.value ? Icons.visibility : Icons.visibility_off)))),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr.cancel)),
        FilledButton(onPressed: done, child: Text(tr.releaseFunds))],
    );
  }
}

class _ReleaseAuthDialog extends HookConsumerWidget {
  const _ReleaseAuthDialog({required this.agreementId, this.milestoneId});
  final String agreementId;
  final String? milestoneId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final password = useTextEditingController(), code = useTextEditingController();
    final busy = useState(false), hidden = useState(true);
    final error = useState<String?>(null);
    return PopScope(canPop: !busy.value, child: AlertDialog(
      title: Text(tr.confirmReleaseIdentity),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr.releaseAuthenticationExplanation),
        const SizedBox(height: 16),
        TextField(controller: password, obscureText: hidden.value, autocorrect: false, enableSuggestions: false, autofillHints: const [AutofillHints.password], enabled: !busy.value,
          decoration: InputDecoration(labelText: tr.password, suffixIcon: IconButton(onPressed: () => hidden.value = !hidden.value, icon: Icon(hidden.value ? Icons.visibility : Icons.visibility_off)))),
        const SizedBox(height: 12),
        TextField(controller: code, enabled: !busy.value, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
          decoration: InputDecoration(labelText: tr.authenticatorCodeOptional)),
        if (error.value != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error.value!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      ])),
      actions: [TextButton(onPressed: busy.value ? null : () => Navigator.pop(context, false), child: Text(tr.cancel)),
        FilledButton(onPressed: busy.value ? null : () async {
          if (password.text.isEmpty) return;
          busy.value = true; error.value = null;
          await ref.read(releaseFundsViewModelProvider(agreementId).notifier).releaseFunds(password: password.text, totp: code.text, milestoneId: milestoneId);
          if (!context.mounted) return;
          final result = ref.read(releaseFundsViewModelProvider(agreementId));
          if (!result.hasError) { Navigator.pop(context, true); return; }
          error.value = failureText(result.error!); busy.value = false;
        }, child: busy.value ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2)) : Text(tr.releaseFunds))],
    ));
  }
}
