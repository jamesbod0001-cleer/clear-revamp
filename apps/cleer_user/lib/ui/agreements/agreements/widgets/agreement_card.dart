import 'package:cleer/domain/policies/agreement_action_policy.dart';
import 'package:cleer/ui/agreements/agreements/widgets/agreement_milestone_progress.dart';
import 'package:cleer_core/models/agreement/agreement.dart';
import 'package:cleer_core/models/agreement/agreement_enums.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:skeletonizer/skeletonizer.dart';

class AgreementCard extends ConsumerWidget {
  const AgreementCard({
    super.key,
    required this.agreement,
    this.isLast = false,
    this.useCardStyle = false,
  });

  final Agreement agreement;
  final bool isLast;
  final bool useCardStyle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context)!;
    final user = ref.watch(userProfileProvider).value;

    Widget content = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Skeleton.replace(
          replacement: const Bone.circle(size: 44),
          child: Builder(builder: (context) {
            // One clear icon per state: dispute, closed, completed, otherwise goods or services.
            final (icon, bg, fg) = switch (agreement.status) {
              AgreementStatus.disputed => (PhosphorIconsDuotone.flag, AppColors.errorLight, AppColors.error),
              AgreementStatus.cancelled || AgreementStatus.rejected => (PhosphorIconsDuotone.prohibit, AppColors.grayComponent, AppColors.grey600),
              AgreementStatus.released => (PhosphorIconsDuotone.checkCircle, AppColors.successLight, AppColors.success),
              _ => (agreement.category == AgreementCategory.physicalGoods ? PhosphorIconsDuotone.package : PhosphorIconsDuotone.briefcase, AppColors.brandTint, AppColors.secondary),
            };
            return Ink(
              decoration: BoxDecoration(shape: BoxShape.circle, color: bg),
              child: SizedBox.square(
                dimension: 44,
                child: Center(child: PhosphorIcon(icon, size: 20, color: fg)),
              ),
            );
          }),
        ),
        Gap(Dimens.spacing.sp10),
        Expanded(
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        agreement.getDisplayTitle(context, currentUser: user),
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, height: 1.3, color: AppColors.grey800),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Gap(Dimens.spacing.sp4),
                      if (agreement.dueDate != null) Text(
                        l10n.dueDate(DateFormat('d MMM').format(agreement.dueDate!)),
                        style: const TextStyle(fontSize: 12, height: 1.3, color: AppColors.grey600),
                      ),
                      Gap(Dimens.spacing.sp4),
                      agreement.getActionWidget(context, currentUser: user),
                    ],
                  ),
                ),
                const Gap(8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${l10n.nairaSign}${NumberFormat('#,###.##').format(agreement.amount)}',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000),
                    ),
                    Skeleton.replace(
                      replacement: Bone(
                        width: Dimens.size.s56,
                        height: Dimens.size.s22,
                        borderRadius: BorderRadius.circular(Dimens.radius.r20),
                      ),
                      child: Ink(
                        decoration: BoxDecoration(
                          color: agreement.getStatusPillColor(context),
                          borderRadius: BorderRadius.circular(
                            Dimens.radius.r20,
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        child: Text(
                          agreement.getStatusText(context, me: user?.id),
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w400, height: 1.3, color: agreement.getStatusTextColor(context)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );

    void open() {
      if (agreementUsesAcceptanceRoute(agreement, user?.id)) {
        AcceptAgreementRoute(shortCode: agreement.shortCode).push(context);
      } else {
        AgreementDetailsRoute(id: agreement.id!, $extra: agreement).go(context);
      }
    }

    // Prototype card: white, 12px radius, hairline border, progress inside the card.
    return Material(
      color: context.color.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppColors.surfaceSoft)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            content,
            if (agreement.disbursementType == DisbursementType.milestones) ...[
              const Gap(10),
              AgreementMilestoneProgress(agreement: agreement, compact: true),
            ],
          ]),
        ),
      ),
    );
  }
}
