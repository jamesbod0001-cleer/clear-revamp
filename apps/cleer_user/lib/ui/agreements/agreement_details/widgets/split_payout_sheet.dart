import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_api/cleer_api.dart'
    show growthRepositoryProvider, sendClientWriteForResult;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

Future<void> showSplitPayouts(BuildContext context, String agreementId) =>
    showDialog<void>(
      context: context,
      builder: (_) => _SplitPayoutDialog(agreementId),
    );

class _SplitPayoutDialog extends HookConsumerWidget {
  const _SplitPayoutDialog(this.agreementId);

  final String agreementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final revision = useState(0);
    final details = useMemoized(
      () => sendClientWriteForResult(Amplify.API, 'splitPayoutDetails', {
        'agreementId': agreementId,
      }),
      [agreementId, revision.value],
    );
    final snapshot = useFuture(details, preserveState: false);
    final data = snapshot.data;
    final shares =
        (data?['shares'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final amounts =
        (data?['amounts'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final canEdit = data?['canEdit'] == true;
    final naira = NumberFormat.currency(locale: 'en_NG', symbol: '₦');
    String paymentStatus(Object? status) => switch (status) {
      'SUCCESSFUL' => tr.splitPayoutPaid,
      'PENDING' => tr.splitPayoutSending,
      'FAILED' => tr.splitPayoutDelayed,
      _ => tr.splitPayoutWaiting,
    };
    Future<void> edit({String? payeeId, String? name}) async {
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) =>
            _SplitPayeeEditor(agreementId, payeeId: payeeId, name: name),
      );
      if (saved == true && context.mounted) revision.value++;
    }

    return AlertDialog(
      title: Text(tr.splitPayouts),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr.splitPayoutExplanation),
            const SizedBox(height: 16),
            if (snapshot.connectionState != ConnectionState.done)
              const LinearProgressIndicator(),
            if (snapshot.hasError) ...[
              Text(failureText(snapshot.error!)),
              TextButton(
                onPressed: () => revision.value++,
                child: Text(tr.tryAgain),
              ),
            ],
            if (data != null) ...[
              if (shares.isEmpty) Text(tr.splitPayoutEmpty),
              if (data['payoutHold'] == true) Text(tr.splitPayoutOnHold),
              if (shares.isNotEmpty && data['disputeSplit'] == true)
                Text(tr.splitPayoutDisputeOutcome),
              if (data['disputeSplit'] != true)
                for (final share in shares)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(share['name'] as String),
                    subtitle: Text(
                      '${share['percent']}% · ${naira.format(amounts.firstWhere((p) => p['id'] == share['id'])['amount'])} · ${paymentStatus(share['status'])}',
                    ),
                    trailing: canEdit
                        ? IconButton(
                            tooltip: tr.splitPayoutRemove,
                            onPressed: () => edit(
                              payeeId: share['id'] as String,
                              name: share['name'] as String,
                            ),
                            icon: const Icon(Icons.remove_circle_outline),
                          )
                        : null,
                  ),
              if (amounts.isNotEmpty && data['disputeSplit'] != true)
                Text(
                  tr.splitPayoutYourShare(
                    naira.format(amounts.first['amount']),
                  ),
                ),
              if (!canEdit && shares.isNotEmpty && data['disputeSplit'] != true)
                Text(tr.splitPayoutLocked),
              if (canEdit && shares.isNotEmpty) Text(tr.splitPayoutChangeHelp),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr.close),
        ),
        if (canEdit)
          FilledButton(
            onPressed: () => edit(),
            child: Text(tr.splitPayoutAddOrChange),
          ),
      ],
    );
  }
}

class _SplitPayeeEditor extends HookConsumerWidget {
  const _SplitPayeeEditor(this.agreementId, {this.payeeId, this.name});

  final String agreementId;
  final String? payeeId;
  final String? name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final removing = payeeId != null;
    final phone = useTextEditingController();
    final percent = useTextEditingController();
    final password = useTextEditingController();
    final code = useTextEditingController();
    final matchedName = useState<String?>(null);
    final checkedPhone = useState<String?>(null);
    final busy = useState(false);
    final error = useState<String?>(null);
    final confirmed = removing || matchedName.value != null;

    Future<void> submit() async {
      busy.value = true;
      error.value = null;
      try {
        if (!confirmed) {
          final digits = phone.text.replaceAll(RegExp(r'\D'), '');
          final national = digits.startsWith('234')
              ? digits.substring(3)
              : digits.replaceFirst(RegExp(r'^0'), '');
          if (!RegExp(r'^[789]\d{9}$').hasMatch(national)) {
            error.value = tr.splitPayoutInvalidPhone;
            return;
          }
          final normalised = '+234$national';
          final result =
              await runGrowth(
                    ref.read(growthRepositoryProvider),
                    'lookupRecipient',
                    {'phone': normalised},
                  )
                  as Map;
          if (!context.mounted) return;
          if (result['found'] != true) {
            error.value = tr.splitPayoutPersonNotFound;
            return;
          }
          checkedPhone.value = normalised;
          matchedName.value = result['name'] as String;
          return;
        }
        final share = int.tryParse(percent.text);
        if (!removing && (share == null || share < 1 || share > 90)) {
          error.value = tr.splitPayoutInvalidShare;
          return;
        }
        if (password.text.isEmpty) {
          error.value = tr.splitPayoutEnterPassword;
          return;
        }
        await sendClientWriteForResult(
          Amplify.API,
          removing ? 'removeSplitPayee' : 'saveSplitPayee',
          {
            'agreementId': agreementId,
            'password': password.text,
            'totp': code.text,
            if (removing) 'payeeId': payeeId,
            if (!removing) ...{
              'phone': checkedPhone.value,
              'expectedName': matchedName.value,
              'percent': share,
            },
          },
        );
        dealTouched(agreementId);
        if (context.mounted) Navigator.pop(context, true);
      } catch (e) {
        if (context.mounted) error.value = failureText(e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return PopScope(
      canPop: !busy.value,
      child: AlertDialog(
        title: Text(
          removing ? tr.splitPayoutRemove : tr.splitPayoutAddOrChange,
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (removing) Text(tr.splitPayoutRemovePrompt(name!)),
              if (!removing)
                TextField(
                  controller: phone,
                  enabled: !busy.value,
                  keyboardType: TextInputType.phone,
                  onChanged: (_) {
                    matchedName.value = null;
                    checkedPhone.value = null;
                    error.value = null;
                  },
                  decoration: InputDecoration(labelText: tr.splitPayoutPhone),
                ),
              if (!removing && confirmed) ...[
                const SizedBox(height: 12),
                Text(tr.splitPayoutConfirmName(matchedName.value!)),
                TextField(
                  controller: percent,
                  enabled: !busy.value,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(2),
                  ],
                  decoration: InputDecoration(
                    labelText: tr.splitPayoutSharePercent,
                  ),
                ),
              ],
              if (confirmed) ...[
                TextField(
                  controller: password,
                  enabled: !busy.value,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(labelText: tr.password),
                ),
                TextField(
                  controller: code,
                  enabled: !busy.value,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  decoration: InputDecoration(
                    labelText: tr.authenticatorCodeOptional,
                  ),
                ),
              ],
              if (error.value != null) ...[
                const SizedBox(height: 12),
                Text(
                  error.value!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy.value ? null : () => Navigator.pop(context),
            child: Text(tr.cancel),
          ),
          FilledButton(
            onPressed: busy.value ? null : submit,
            child: busy.value
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2),
                  )
                : Text(
                    confirmed ? tr.splitPayoutSave : tr.splitPayoutCheckName,
                  ),
          ),
        ],
      ),
    );
  }
}
