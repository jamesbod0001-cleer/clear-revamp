import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

/// Asks for the Cleer PIN (or the password, on an account with no PIN) before a deal's payout is moved to another
/// account. The server checks it, as it does for a release. Null when the person cancels.
Future<String?> askPayoutMoveSecret(BuildContext context) =>
    showDialog<String>(context: context, barrierDismissible: false, builder: (_) => const _PayoutMoveSecretDialog());

class _PayoutMoveSecretDialog extends HookWidget {
  const _PayoutMoveSecretDialog();
  @override
  Widget build(BuildContext context) {
    final secret = useTextEditingController();
    final hidden = useState(true);
    void done() {
      if (secret.text.isNotEmpty) Navigator.pop(context, secret.text);
    }

    return AlertDialog(
      title: Text(tr.payoutMovePinTitle),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr.payoutMovePinBody),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('payout-move-secret'),
          controller: secret,
          obscureText: hidden.value,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          onSubmitted: (_) => done(),
          decoration: InputDecoration(
            labelText: tr.payoutMovePinLabel,
            suffixIcon: IconButton(onPressed: () => hidden.value = !hidden.value, icon: Icon(hidden.value ? Icons.visibility : Icons.visibility_off)),
          ),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr.cancel)),
        FilledButton(key: const ValueKey('payout-move-confirm'), onPressed: done, child: Text(tr.payoutMovePinConfirm)),
      ],
    );
  }
}
