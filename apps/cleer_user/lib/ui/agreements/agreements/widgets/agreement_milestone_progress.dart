import 'package:cleer/domain/providers/milestone/milestone_provider.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/milestone/milestone_enums.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// Gap 05 — segmented milestone progress, used on AgreementCard and details.
class AgreementMilestoneProgress extends ConsumerWidget {
  const AgreementMilestoneProgress({super.key, required this.agreement, this.compact = true});

  final Agreement agreement;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (agreement.disbursementType != DisbursementType.milestones || agreement.id == null) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context)!;
    final milestones = ref.watch(agreementMilestonesProvider(agreement.id!)).value;
    if (milestones == null || milestones.isEmpty) return const SizedBox.shrink();

    final activeIndex = milestones.indexWhere((m) => m.id == agreement.activeMilestoneId);
    final active = activeIndex == -1 ? null : milestones[activeIndex];

    Color segment(int i) {
      final m = milestones[i];
      if (m.status == MilestoneStatus.released) return context.color.green700;
      if (i == activeIndex) return context.color.primaryBlue;
      return context.color.outline;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          spacing: Dimens.spacing.sp4,
          children: [
            for (var i = 0; i < milestones.length; i++)
              Expanded(
                child: Container(
                  height: compact ? 4 : 6,
                  decoration: BoxDecoration(
                    color: segment(i),
                    borderRadius: BorderRadius.circular(Dimens.radius.r8),
                  ),
                ),
              ),
          ],
        ),
        if (active != null) ...[
          Gap(Dimens.spacing.sp6),
          Text(
            l10n.milestoneProgressLabel(
              active.order,
              milestones.length,
              '${l10n.nairaSign}${NumberFormat('#,###.##').format(active.amount)}',
            ),
            style: context.typo.bodySmall.copyWith(color: context.color.grey600),
          ),
        ],
      ],
    );
  }
}
