import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';

/// Profile → Close account. One question, then an honest alternative to leaving (pause, a review, or a chat).
/// No fee-free offer: Cleer never pays a deal's fee. Every answer is logged (submitExitSurvey) even if the user stays.
enum ExitReason { fees, slow, dispute, rarelyUse, other }

class ExitSurveySheet extends HookWidget {
  ExitSurveySheet({super.key, required this.onPause, required this.onCloseAnyway, this.onContactSupport, this.onRequestReview});
  final Future<void> Function() onPause;
  final Future<void> Function(ExitReason?) onCloseAnyway;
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
          context.pop();
          await onCloseAnyway(r);
        },
        child: Text(tr.closeMyAccountAnyway),
      ),
      const Gap(12),
    ]);
  }
}
