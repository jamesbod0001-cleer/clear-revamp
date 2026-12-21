import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart' show CleerRules;
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';

/// Whole hours left before Cleer's decision is due (rounded up), between 0 and the decision window.
int disputeHoursLeft(DateTime decisionBy, DateTime now) {
  final total = CleerRules.disputeDecision.inHours;
  final minutes = decisionBy.difference(now).inMinutes;
  if (minutes <= 0) return 0;
  return ((minutes + 59) ~/ 60).clamp(0, total);
}

/// Prototype dispute header: when Cleer decides (the report time plus [CleerRules.disputeDecision], the same window the
/// server's deadline sweeper uses), how long is left with the money locked, and the real person reviewing it.
class DisputeDecisionCard extends StatelessWidget {
  const DisputeDecisionCard({super.key, required this.dispute, required this.lockedAmount, this.reviewerName, this.now});
  final DisputeCase dispute;
  /// "Funmi A." (first name and last initial only), or null while no one is assigned.
  final String? reviewerName;
  final double lockedAmount;
  /// For tests; the clock otherwise.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final by = dispute.decisionBy;
    if (by == null || !dispute.isOpen) return const SizedBox.shrink();
    final left = disputeHoursLeft(by, now ?? DateTime.now());
    final reviewer = (reviewerName ?? '').trim();
    return Container(
      key: const Key('dispute-decision'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: context.color.outline)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr.disputeDecisionBy(DateFormat('EEE d MMM, h:mm a').format(by)), style: context.typo.titleMedium.copyWith(color: context.color.secondary)),
        const Gap(4),
        Text(tr.disputeHoursLeft(left, CleerRules.disputeDecision.inHours, naira(lockedAmount)), style: context.typo.bodySmall.copyWith(color: context.color.grey800)),
        const Gap(8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: left / CleerRules.disputeDecision.inHours,
            minHeight: 6,
            backgroundColor: AppColors.grayComponent,
            color: AppColors.brandDeep,
          ),
        ),
        const Gap(12),
        Row(children: [
          PhosphorIcon(reviewer.isEmpty ? PhosphorIconsRegular.hourglass : PhosphorIconsFill.userCircle, size: 20, color: AppColors.secondary),
          const Gap(8),
          Expanded(
            child: Text(
              reviewer.isEmpty ? tr.disputeWaitingReviewer : tr.disputeReviewing(reviewer),
              key: const Key('dispute-reviewer'),
              style: context.typo.bodySmall.copyWith(color: context.color.grey800, fontWeight: FontWeight.w600),
            ),
          ),
        ]),
      ]),
    );
  }
}

/// Prototype dispute timeline: the report, an unboxing video when one was sent, the reply being waited for, and the
/// decision. Built from what the parties can already read (the dispute and its evidence).
class DisputeTimeline extends StatelessWidget {
  const DisputeTimeline({super.key, required this.dispute, required this.evidence, required this.reasonLabel, required this.raisedByMe, required this.iAmRespondent, required this.otherName});
  final DisputeCase dispute;
  final List<DisputeEvidenceItem> evidence;
  final String reasonLabel, otherName;
  final bool raisedByMe, iAmRespondent;

  @override
  Widget build(BuildContext context) {
    final f = DateFormat('EEE d MMM, h:mm a');
    final video = evidence.where((e) => e.kind == 'VIDEO').firstOrNull;
    final waiting = dispute.isOpen && dispute.stage == 'AWAITING_RESPONSE' && dispute.respondBy != null;
    final steps = <(bool, String, String?)>[
      (true, raisedByMe ? tr.disputeTlReported(reasonLabel) : tr.disputeTlReportedBy(otherName, reasonLabel), dispute.openedAt == null ? null : f.format(dispute.openedAt!)),
      // How long the video runs isn't stored with the evidence yet, so only that it arrived and when.
      if (video != null) (true, tr.disputeTlVideo, f.format(video.createdAt)),
      if (waiting) (false, iAmRespondent ? tr.disputeTlWaitingYou(f.format(dispute.respondBy!)) : tr.disputeTlWaiting(otherName, f.format(dispute.respondBy!)), null),
      (!dispute.isOpen, tr.disputeTlDecision, dispute.decidedAt == null ? null : f.format(dispute.decidedAt!)),
    ];
    return Column(key: const Key('dispute-timeline'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.disputeIssueStatus, style: context.typo.titleMedium),
      const Gap(8),
      for (final (done, title, sub) in steps)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(done ? Icons.check_circle : Icons.radio_button_unchecked, size: 20, color: done ? AppColors.success : AppColors.border),
            const Gap(10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600)),
                if (sub != null) Text(sub, style: context.typo.bodySmall),
              ]),
            ),
          ]),
        ),
    ]);
  }
}
