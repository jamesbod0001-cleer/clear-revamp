import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';

/// Profile → Close account. One question, then an honest alternative to leaving (pause, a review, or a chat).
/// No fee-free offer: Cleer never pays a deal's fee. Every answer is logged (submitExitSurvey) even if the user stays.
enum ExitReason { fees, slow, dispute, rarelyUse, other }

class ExitSurveySheet extends HookWidget {
  ExitSurveySheet({super.key, required this.onPause, required this.onCloseAnyway, this.onClosed, this.onContactSupport, this.onRequestReview});
  final Future<void> Function() onPause;

  /// Closes the account with the password typed, and the authenticator code when one was given (account-action
  /// `close`). Returns null once the account is closed, or the sentence to show beside the password.
  final Future<String?> Function(ExitReason? reason, String password, String? authenticatorCode) onCloseAnyway;

  /// After the account is closed and this sheet has gone: the app says so and signs out.
  final Future<void> Function()? onClosed;
  /// Records that the person chose to talk to support instead of leaving. Nothing is shown for it.
  final void Function(ExitReason)? onContactSupport;
  /// "Bad dispute experience": files a review request staff see (account-action requestDisputeReview). True when sent.
  final Future<bool> Function()? onRequestReview;

  static Future<void> show(BuildContext context, ExitSurveySheet s) => CustomBottomSheet.show(context: context, scrollable: true, child: s);

  @override
  Widget build(BuildContext context) {
    final reason = useState<ExitReason?>(null);
    final labels = {
      ExitReason.fees: tr.feesAreTooHigh,
      ExitReason.slow: tr.payoutsOrReleasesAreSlow,
      ExitReason.dispute: tr.iHadABadDisputeExperience,
      ExitReason.rarelyUse: tr.iDonTBuyOrSell,
      ExitReason.other: tr.somethingElse,
    };
    final offers = {
      // Pausing costs nobody anything and keeps their history; there is no fee-free offer.
      ExitReason.fees: (tr.pauseInsteadKeepYourTrustScore, tr.pauseMyAccount),
      ExitReason.slow: (tr.pauseInsteadKeepYourTrustScore, tr.pauseMyAccount),
      ExitReason.dispute: (tr.aSeniorCaseManagerWillReview, tr.requestAReview),
      ExitReason.rarelyUse: (tr.pauseInsteadKeepYourTrustScore, tr.pauseMyAccount),
      ExitReason.other: (tr.tellUsWhatWentWrongA, tr.openChat),
    };
    final r = reason.value;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tr.beforeYouGo, style: context.typo.headlineSmall),
      const Gap(4),
      Text(tr.whatSTheMainReasonWe, style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
      const Gap(16),
      for (final e in labels.entries)
        RadioListTile<ExitReason>(value: e.key, groupValue: r, onChanged: (v) => reason.value = v, title: Text(e.value), contentPadding: EdgeInsets.zero),
      if (r != null) ...[
        const Gap(8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: context.color.successLight, borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(offers[r]!.$1, style: context.typo.titleSmall),
            const Gap(10),
            FilledButton(
              onPressed: () async {
                final router = GoRouter.of(context);
                context.pop();
                if (r == ExitReason.dispute && onRequestReview != null) {
                  // The request is filed first, then the chat it went into opens so they can add details.
                  if (await onRequestReview!()) router.push(HelpSupportRoute().location);
                  return;
                }
                if (r == ExitReason.other || r == ExitReason.dispute) {
                  onContactSupport?.call(r);
                  return HelpSupportRoute().push(context);
                }
                await onPause();
              },
              child: Text(offers[r]!.$2),
            ),
          ]),
        ),
      ],
      TextButton(
        style: TextButton.styleFrom(foregroundColor: context.color.error),
        onPressed: () async {
          final sure = await showDialog<bool>(
            context: context,
            builder: (d) => AlertDialog(
              title: Text(tr.closeAccountConfirmTitle),
              content: Text(tr.closeAccountConfirmBody),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr.keepMyAccount)),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: context.color.error),
                  onPressed: () => Navigator.pop(d, true),
                  child: Text(tr.closeAccountConfirmAction),
                ),
              ],
            ),
          );
          if (sure != true || !context.mounted) return;
          // Only Cleer Support can reopen a closed account, so the password is asked for first. A wrong one keeps the
          // box open with a plain message, and nothing changes.
          final closed = await showDialog<bool>(
            context: context,
            builder: (_) => _ClosePasswordDialog(onClose: (password, code) => onCloseAnyway(r, password, code)),
          );
          if (closed != true || !context.mounted) return;
          context.pop();
          await onClosed?.call();
        },
        child: Text(tr.closeMyAccountAnyway),
      ),
      const Gap(12),
    ]);
  }
}

/// The account's password, and its authenticator code if it has one, before the account is closed.
class _ClosePasswordDialog extends HookWidget {
  const _ClosePasswordDialog({required this.onClose});
  final Future<String?> Function(String password, String? authenticatorCode) onClose;

  @override
  Widget build(BuildContext context) {
    final password = useTextEditingController(), code = useTextEditingController();
    final busy = useState(false), hidden = useState(true);
    final error = useState<String?>(null);
    useListenable(password);

    Future<void> submit() async {
      if (password.text.isEmpty || busy.value) return;
      busy.value = true;
      error.value = null;
      final refused = await onClose(password.text, code.text.isEmpty ? null : code.text);
      if (!context.mounted) return;
      if (refused == null) {
        Navigator.pop(context, true);
        return;
      }
      error.value = refused;
      busy.value = false;
    }

    return PopScope(
      canPop: !busy.value,
      child: AlertDialog(
        key: const Key('close-account-password'),
        title: Text(tr.closeAccountPasswordTitle),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.closeAccountPasswordBody),
            const Gap(16),
            TextField(
              key: const Key('close-account-password-field'),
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
              key: const Key('close-account-code-field'),
              controller: code,
              enabled: !busy.value,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
              decoration: InputDecoration(labelText: tr.authenticatorCodeOptional),
            ),
            if (error.value != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(error.value!, key: const Key('close-account-error'), style: TextStyle(color: context.color.error)),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: busy.value ? null : () => Navigator.pop(context, false), child: Text(tr.keepMyAccount)),
          TextButton(
            key: const Key('close-account-password-confirm'),
            style: TextButton.styleFrom(foregroundColor: context.color.error),
            onPressed: busy.value || password.text.isEmpty ? null : submit,
            child: busy.value ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2)) : Text(tr.closeAccountConfirmAction),
          ),
        ],
      ),
    );
  }
}
