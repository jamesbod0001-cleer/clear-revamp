import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// Fee-1-Plan: what Cleer costs, built from [CleerRules.activeFeePlan] so the page follows the plan the backend
/// charges. Today that is the flat fee; the design's simpler plan is kept as data ([CleerRules.simpleFeePlanProposal]).
class FeePlanScreen extends StatelessWidget {
  const FeePlanScreen({super.key, this.plan = CleerRules.activeFeePlan});
  final FeePlan plan;

  static String _pct(double rate) {
    final p = rate * 100;
    return '${p == p.roundToDouble() ? p.toStringAsFixed(0) : p.toStringAsFixed(1)}%';
  }

  /// One row per part of the plan: what, who it is for, and the price.
  static List<(String, String, String)> rows(FeePlan plan) => [
        if (plan.freeFirstDeals > 0) (tr.sellFeeFirstDeals(plan.freeFirstDeals), tr.sellFeeFirstDealsSub, tr.sellFeeFree),
        if (plan.freeBelow > 0) (tr.sellFeeSmallDeals(naira(plan.freeBelow)), tr.sellFeeSmallDealsSub, tr.sellFeeFree),
        (
          plan.freeFirstDeals > 0 || plan.freeBelow > 0 ? tr.sellFeeEverythingElse : tr.sellFeeEveryDeal,
          plan.cap != null ? tr.sellFeeCap(naira(plan.cap!)) : tr.sellFeeNoCap,
          // The flat part of the fee is part of the price, so it is shown with the rate.
          plan.flat > 0 ? '${_pct(plan.rate)} + ${naira(plan.flat)}' : _pct(plan.rate),
        ),
        (
          tr.sellFeePayouts,
          plan.freePayouts ? tr.sellFeePayoutsSub : tr.sellFeePayoutsCharge(naira(CleerRules.payoutSendCostSmall), naira(CleerRules.payoutSendCostLarge)),
          plan.freePayouts ? tr.sellFeeFree : tr.sellFeeBankCharge,
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final r = rows(plan);
    return FlowPage(
      title: tr.sellFeeTitle,
      listenText: tr.sellFeeSub,
      children: [
        FlowHeading(tr.sellFeeTitle, sub: tr.sellFeeSub),
        KitCard(
          key: const Key('fee-plan'),
          child: Column(children: [
            for (final (i, (what, sub, price)) in r.indexed) ...[
              if (i > 0) const Divider(height: 20),
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(what, style: Theme.of(context).textTheme.titleSmall),
                    Text(sub, style: Theme.of(context).textTheme.bodySmall),
                  ]),
                ),
                const Gap(8),
                KitPill(price, tone: price == tr.sellFeeFree ? KitTone.good : KitTone.neutral),
              ]),
            ],
          ]),
        ),
        const Gap(16),
        FlowLabel(tr.sellFeePaysFor),
        for (final t in [tr.sellFeePays1, tr.sellFeePays2, tr.sellFeePays3, tr.sellFeePays4]) KitRule(t, tone: KitTone.good),
        const Gap(16),
        KitNote(text: tr.sellFeeCashback('${(CleerRules.goldCashbackRate * 100).round()}%')),
        const Gap(8),
        KitBanner(tone: KitTone.info, icon: PhosphorIconsFill.info, text: tr.sellFeeWhoPays),
      ],
    );
  }
}
