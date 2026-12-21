import 'package:cleer/ui/preview/guest_gate.dart' show blockedInPreview;
import 'package:cleer/ui/core/widgets/offline_money.dart';
import 'package:cleer/domain/providers/milestone/milestone_provider.dart';
import 'release_auth_dialog.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:cleer_core/utils/fee_calculator.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

class ReleaseFundsBottomSheet extends HookConsumerWidget {
  const ReleaseFundsBottomSheet({super.key, required this.agreement});

  final Agreement agreement;

  static Future<void> show(BuildContext context, {required Agreement agreement}) async {
    // Look-around mode: the sign-up sheet instead, as for every money action in the preview.
    if (blockedInPreview(context)) return;
    await CustomBottomSheet.show(context: context, scrollable: true, child: ReleaseFundsBottomSheet(agreement: agreement));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = useState(false);
    final l10n = AppLocalizations.of(context)!;
    // The seller's first name, as on the rest of the deal page.
    final sellerName = (agreement.recipientName ?? agreement.recipient?.firstName ?? '').trim();
    final seller = sellerName.isEmpty ? l10n.theVendor : sellerName.split(' ').first;

    // (title and button, who gets how much, the one rule)
    late String title, receives, body;
    // The time left to report a problem after release, from the rules (CleerRules.releaseCoolOff), never typed in.
    final hours = l10n.releaseSheetHours(CleerRules.releaseCoolOff.inHours);
    // The stage this sheet approves. Null while the stages load: the button stays off, so nothing is released for a stage not shown.
    String? shownMilestoneId;
    var stageLoading = false;
    if (agreement.disbursementType == .milestones && agreement.id != null) {
      final milestones = ref.watch(agreementMilestonesProvider(agreement.id!)).value ?? [];
      final milestone = milestones.firstWhereOrNull((m) => m.id == agreement.activeMilestoneId);
      shownMilestoneId = milestone?.id;
      stageLoading = milestone == null;
      title = milestone == null ? l10n.releaseFunds : l10n.releaseMilestonePaymentTitle(milestone.order);
      // What arrives: the stage amount less the bank transfer charge. Not shown until the stage is known.
      final stage = (milestone?.amount ?? 0).toDouble();
      final arrives = PaymentBreakdown.of(item: stage, feeBearer: agreement.feeBearer, feeWaived: agreement.feeWaived).sellerReceives;
      receives = milestone == null ? '' : l10n.releaseSheetStageReceives(seller, naira(arrives < 0 ? 0 : arrives), milestone.name);
      body = milestone == null ? '' : l10n.releaseSheetBodyStage(hours);
    } else {
      // Prototype v2: the amount in the question.
      title = l10n.releaseSheetTitleAmount(naira(agreement.amount));
      // What the seller really gets: the item price less any part of the payment fee they bear.
      receives = l10n.releaseSheetReceives(seller, naira(agreement.breakdown.sellerReceives));
      body = agreement.category == .physicalGoods ? l10n.releaseSheetBodyGoods(hours) : l10n.releaseSheetBodyService(hours);
    }

    // The buyer can't read the seller's payout account itself: the server gives the bank, the name and the last four.
    final own = agreement.payoutDestination;
    final dest = own != null
        ? (accountName: own.accountName, bankName: own.bankName)
        : agreement.payeeAccountName != null
            ? (accountName: agreement.payeeAccountName!, bankName: agreement.payeeBankName ?? '')
            : null;
    final last4 = own != null
        ? (own.accountNumber.length < 4 ? '' : own.accountNumber.substring(own.accountNumber.length - 4))
        : agreement.payeeLast4 ?? '';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StatusCircleIcon(type: .unknown),
        Gap(Dimens.spacing.sp24),
        Text(title, style: context.typo.headlineSmall),
        Gap(Dimens.spacing.sp8),
        Text(body, style: context.typo.bodyMedium.copyWith(color: context.color.grey800, fontWeight: AppFontWeights.regular)),
        Gap(Dimens.spacing.sp16),
        Text(receives, key: const ValueKey('release-receives'), style: context.typo.titleMedium.copyWith(color: AppColors.secondary)),
        // NEW (gap 10): show exactly where the money goes before an irreversible action.
        if (dest != null) ...[
          Gap(Dimens.spacing.sp12),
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
                child: Center(child: PhosphorIcon(PhosphorIconsRegular.bank, color: AppColors.brandDeep, size: Dimens.size.s20)),
              ),
              Gap(Dimens.spacing.sp12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(dest.accountName, style: context.typo.titleSmall),
                  Gap(Dimens.spacing.sp4),
                  Text([if (dest.bankName.isNotEmpty) dest.bankName, if (last4.isNotEmpty) '••••$last4'].join(' '), key: const ValueKey('release-bank'), style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
                ]),
              ),
            ]),
          ),
        ],
        Gap(Dimens.spacing.sp24),
        const OfflineMoneyNotice(OfflineMoney.release),
        if (stageLoading && agreement.id != null)
          TextButton(onPressed: () => ref.invalidate(agreementMilestonesProvider(agreement.id!)), child: Text(l10n.releaseSheetReload)),
        PrimaryButton(
          onPressed: stageLoading || busy.value || agreement.id == null ? null : () async {
            if (busy.value || blockedOffline(context, ref, OfflineMoney.release)) return;
            busy.value = true;
            try {
              if (!await confirmReleaseAuthentication(context, ref, agreement.id!, milestoneId: shownMilestoneId) || !context.mounted) return;
              context.pop();
            } finally {
              if (context.mounted) busy.value = false;
            }
          },
          child: Text(l10n.releaseSheetYes),
        ),
        Gap(Dimens.spacing.sp12),
        TextButton(onPressed: () => context.pop(), child: Text(l10n.releaseSheetNotYet)),
        Gap(Dimens.spacing.sp24),
      ],
    );
  }
}
