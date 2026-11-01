import 'package:cleer/domain/providers/milestone/milestone_provider.dart';
import 'release_auth_dialog.dart';
import 'package:cleer/ui/agreements/agreement_details/view_model/release_funds_view_model.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/rate_counterparty_sheet.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class ReleaseFundsBottomSheet extends ConsumerWidget {
  const ReleaseFundsBottomSheet({super.key, required this.agreement});

  final Agreement agreement;

  static Future<void> show(BuildContext context, {required Agreement agreement}) =>
      CustomBottomSheet.show(context: context, child: ReleaseFundsBottomSheet(agreement: agreement));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final fmt = NumberFormat('#,###.##');

    late String title, subtitle, body, actionText;
    if (agreement.category == .physicalGoods) {
      title = "${l10n.releaseFunds}?";
      subtitle = l10n.releasePhysicalGoodsWarningSubtitle(
          '${l10n.nairaSign}${fmt.format(agreement.amount)}', agreement.recipient?.fullName ?? l10n.theVendor);
      body = l10n.releasePhysicalGoodsWarningBody;
      actionText = l10n.releaseFunds;
    } else if (agreement.disbursementType == .milestones) {
      final milestones = ref.watch(agreementMilestonesProvider(agreement.id!)).value ?? [];
      final milestone = milestones.firstWhereOrNull((m) => m.id == agreement.activeMilestoneId);
      title = "${l10n.releaseMilestonePaymentTitle(milestone?.order ?? 1)}?";
      subtitle = l10n.releaseMilestoneWarningSubtitle('${l10n.nairaSign}${fmt.format(milestone?.amount ?? 0)}',
          agreement.recipient?.fullName ?? l10n.theProvider, milestone?.name ?? l10n.thisMilestone);
      body = l10n.releaseMilestoneWarningBody;
      actionText = l10n.releasePayment;
    } else {
      title = "${l10n.releasePayment}?";
      subtitle = l10n.releaseServiceWarningSubtitle(
          '${l10n.nairaSign}${fmt.format(agreement.amount)}', agreement.recipient?.fullName ?? l10n.theProvider);
      body = l10n.releaseServiceWarningBody;
      actionText = l10n.releasePayment;
    }

    final dest = agreement.payoutDestination;
    final last4 = dest == null || dest.accountNumber.length < 4
        ? ''
        : dest.accountNumber.substring(dest.accountNumber.length - 4);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StatusCircleIcon(type: .unknown),
        Gap(Dimens.spacing.sp24),
        Text(title, style: context.typo.headlineSmall),
        Gap(Dimens.spacing.sp16),
        Text(subtitle, style: context.typo.bodyMedium.copyWith(color: context.color.grey800, fontWeight: AppFontWeights.regular)),
        // NEW (gap 10): show exactly where the money goes before an irreversible action.
        if (dest != null) ...[
          Gap(Dimens.spacing.sp16),
          Container(
            padding: EdgeInsets.all(Dimens.padding.p12),
            decoration: BoxDecoration(
              color: context.color.white,
              border: Border.all(color: context.color.outline),
              borderRadius: BorderRadius.circular(Dimens.radius.r12),
            ),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(shape: BoxShape.circle, color: context.color.grayComponent),
                child: Center(child: PhosphorIcon(PhosphorIcons.bank(), color: context.color.blue700, size: Dimens.size.s20)),
              ),
              Gap(Dimens.spacing.sp12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(dest.accountName, style: context.typo.titleSmall),
                  Gap(Dimens.spacing.sp4),
                  Text('${dest.bankName} ••••$last4', style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
                ]),
              ),
            ]),
          ),
        ],
        Gap(Dimens.spacing.sp16),
        Text(body, style: context.typo.bodyMedium.copyWith(color: context.color.grey800, fontWeight: AppFontWeights.regular)),
        Gap(Dimens.spacing.sp24),
        PrimaryButton(
          onPressed: () async {
            if (!await confirmReleaseAuthentication(context, ref, agreement.id!) || !context.mounted) return;
            // Capture everything we need before the sheet is popped.
            final container = ProviderScope.containerOf(context);
            final rootContext = Navigator.of(context, rootNavigator: true).context;
            context.pop();
            // NEW (gap 10): only rate after a successful release.
            final result = container.read(releaseFundsViewModelProvider(agreement.id!));
            if (!result.hasError && rootContext.mounted) {
              RateCounterpartySheet.show(rootContext, agreement: agreement);
            }
          },
          child: Text(actionText),
        ),
        Gap(Dimens.spacing.sp12),
        TextButton(onPressed: () => context.pop(), child: Text(l10n.cancel)),
        Gap(Dimens.spacing.sp24),
      ],
    );
  }
}
