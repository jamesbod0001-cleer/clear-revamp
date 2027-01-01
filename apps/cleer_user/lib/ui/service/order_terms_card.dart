import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/deferred_screen.dart';
// The rest of the deposit-order screens load when needed: the pay page shows only this card.
import 'package:cleer/ui/service/service_deposit_screens.dart' deferred as deposit;
import 'package:cleer/ui/service/service_common.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// ---------------- Dep-3 · What the customer sees ----------------

/// The deposit order's terms, agreed before paying: what is paid when, and what happens if the customer cancels.
/// Shown to the buyer on the pay page and the deal page.
class OrderTermsCard extends ConsumerWidget {
  const OrderTermsCard({super.key, required this.agreement, this.canCancel = true});
  final Agreement agreement;
  final bool canCancel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = DepositPlan.fromTerms(agreement.orderTerms, agreement.amount);
    if (plan == null) return const SizedBox.shrink();
    final seller = (agreement.recipientName ?? agreement.recipient?.firstName ?? '').split(' ').first;
    final who = seller.isEmpty ? tr.svcTheSeller : seller;
    final time = agreement.orderTerms?['collectionTime'] as String?;
    final ended = const [AgreementStatus.cancelled, AgreementStatus.rejected, AgreementStatus.released].contains(agreement.status);
    return KitCard(
      key: const Key('svc-order-terms'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(time == null ? tr.svcReadyOn(svcDay(plan.collectionDay)) : tr.svcReadyOnAt(svcDay(plan.collectionDay), time),
            style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        const Gap(8),
        SvcStageRow(lead: '1', title: tr.svcStageDeposit, sub: tr.svcBuyerDepositSub(who, svcDay(plan.startDay)), amount: plan.deposit),
        SvcStageRow(lead: '2', title: tr.svcStageBalance, sub: tr.svcBuyerBalanceSub, amount: plan.balance),
        FlowRow(tr.svcTotal, naira(plan.price), strong: true),
        const Gap(10),
        FlowLabel(tr.svcTermsAgreedNow),
        _Tier(title: tr.svcCancelBefore(svcDay(plan.startDay)), text: tr.svcCancelBeforeText(naira(plan.price))),
        _Tier(title: tr.svcCancelFrom(svcDay(plan.startDay)), text: tr.svcCancelFromText(who, naira(plan.deposit))),
        _Tier(title: tr.svcIfNotDelivered(who), text: tr.svcIfNotDeliveredText),
        if (canCancel && !ended && agreement.id != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('svc-need-cancel'),
              onPressed: () => svcPush<void>(context, DeferredScreen(load: deposit.loadLibrary, builder: () => deposit.DepCancelScreen(id: agreement.id!))),
              child: Text(tr.svcNeedToCancel),
            ),
          ),
      ]),
    );
  }
}

class _Tier extends StatelessWidget {
  const _Tier({required this.title, required this.text});
  final String title, text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(top: 3), child: PhosphorIcon(PhosphorIconsFill.circle, size: 8, color: AppColors.brandDeep)),
          const Gap(8),
          Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '$title  ', style: const TextStyle(fontWeight: FontWeight.w600)),
              TextSpan(text: text),
            ]), style: context.typo.bodySmall.copyWith(color: AppColors.grey800, height: 1.4)),
          ),
        ]),
      );
}
