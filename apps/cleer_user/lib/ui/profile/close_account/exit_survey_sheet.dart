import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';

/// Profile → Close account. One question, then a tailored save offer.
/// Every answer is logged (submitExitSurvey) even if the user stays.
enum ExitReason { fees, slow, dispute, rarelyUse, other }

class ExitSurveySheet extends HookWidget {
  const ExitSurveySheet({super.key, required this.onClaimOffer, required this.onPause, required this.onCloseAnyway});
  final Future<void> Function(ExitReason) onClaimOffer;
  final Future<void> Function() onPause;
  final Future<void> Function(ExitReason?) onCloseAnyway;

  static Future<void> show(BuildContext context, ExitSurveySheet s) => CustomBottomSheet.show(context: context, child: s);

  @override
  Widget build(BuildContext context) {
    final reason = useState<ExitReason?>(null);
    const labels = {
      ExitReason.fees: 'Fees are too high',
      ExitReason.slow: 'Payouts or releases are slow',
      ExitReason.dispute: 'I had a bad dispute experience',
      ExitReason.rarelyUse: 'I don’t buy or sell often',
      ExitReason.other: 'Something else',
    };
    const offers = {
      ExitReason.fees: ('Your next 3 transactions, fee-free', 'Claim 3 free transactions'),
      ExitReason.slow: ('Instant withdrawals are now free — and we’ll review your last payout', 'Review my payout'),
      ExitReason.dispute: ('A senior case manager will review it within 24 hours', 'Request a review'),
      ExitReason.rarelyUse: ('Pause instead — keep your trust score and history', 'Pause my account'),
      ExitReason.other: ('Tell us what went wrong — a real person replies in minutes', 'Open chat'),
    };
    final r = reason.value;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Before you go…', style: context.typo.headlineSmall),
      const Gap(4),
      Text('What’s the main reason? We read every answer.', style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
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
                context.pop();
                if (r == ExitReason.other || r == ExitReason.dispute) return HelpSupportRoute().push(context);
                r == ExitReason.rarelyUse ? await onPause() : await onClaimOffer(r);
              },
              child: Text(offers[r]!.$2),
            ),
          ]),
        ),
      ],
      TextButton(
        style: TextButton.styleFrom(foregroundColor: context.color.error),
        onPressed: () async {
          context.pop();
          await onCloseAnyway(r);
        },
        child: const Text('Close my account anyway'),
      ),
      const Gap(12),
    ]);
  }
}
