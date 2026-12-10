import 'package:cleer/domain/providers/proposals/proposals_provider.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/levels/widgets/levels_screen.dart' show levelSpecs, CleerLevel;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// Back-5-Level, the levels proposal (CleerRules.levelPerksOn). Level names follow the app's levels; the deal counts,
/// Trust Score needs and perks come from the server (RULES.proposals.levelPerks), so nothing here is fixed in code.
class ProposedLevelsScreen extends StatelessWidget {
  const ProposedLevelsScreen({super.key, required this.data});
  final ProposedLevels data;

  static String nameOf(String? code) {
    final level = switch (code) { 'SILVER' => CleerLevel.silver, 'GOLD' => CleerLevel.gold, 'PLATINUM' => CleerLevel.platinum, _ => CleerLevel.bronze };
    return levelSpecs.firstWhere((s) => s.level == level).name;
  }

  static String perkOf(String code) => switch (code) { 'SILVER' => tr.propPerkFeeBack, 'GOLD' => tr.propPerkLowerFee, _ => tr.propPerkSameDay };

  @override
  Widget build(BuildContext context) {
    final d = data;
    final next = d.levels.where((l) => l.level == d.nextLevel).firstOrNull;
    final progress = next == null ? 1.0 : (d.deals / (next.deals == 0 ? 1 : next.deals)).clamp(0.0, 1.0);
    final at = d.levels.indexWhere((l) => l.level == d.level);
    Widget levelRow(String name, String need, String? perk, bool reached, bool current) => KitCard(
          borderColor: current ? AppColors.brandDeep : null,
          child: Row(children: [
            KitIconBox(reached ? PhosphorIconsFill.medal : PhosphorIconsDuotone.medal, bg: reached ? AppColors.brandTint : AppColors.surfaceSoft, fg: reached ? AppColors.brandDeep : AppColors.grey600),
            const Gap(12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
                Text(need, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                if (perk != null) Text(perk, style: context.typo.bodySmall.copyWith(color: AppColors.success, fontWeight: FontWeight.w600)),
              ]),
            ),
          ]),
        );
    Widget counts(IconData icon, String text, Color c) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(children: [PhosphorIcon(icon, size: 16, color: c), const Gap(8), Expanded(child: Text(text, style: context.typo.bodySmall.copyWith(color: AppColors.grey800)))]),
        );
    return FlowPage(
      title: tr.yourLevel,
      children: [
        KitCard(
          key: const Key('prop-level-hero'),
          color: AppColors.brandTint,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d.level == null ? tr.levelBronzeEveryone : tr.propYouAre(nameOf(d.level)), style: context.typo.titleMedium.copyWith(color: AppColors.secondary, fontWeight: FontWeight.w700)),
            const Gap(8),
            ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: progress, minHeight: 8, color: AppColors.brandDeep, backgroundColor: Colors.white)),
            const Gap(8),
            if (next == null)
              Text(tr.propTopLevel, style: context.typo.bodySmall.copyWith(color: AppColors.grey800))
            else ...[
              Text(tr.backLevelMore(d.dealsLeft, nameOf(next.level)), style: context.typo.labelLarge.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
              Text(tr.propDealsTrust(d.deals, next.deals, '${d.trust ?? '—'}'), style: context.typo.bodySmall.copyWith(color: AppColors.grey800)),
            ],
          ]),
        ),
        const Gap(12),
        levelRow(nameOf(null), tr.levelBronzeEveryone, null, true, at < 0),
        for (final (i, l) in d.levels.indexed) ...[
          const Gap(8),
          levelRow(nameOf(l.level), l.trust == 0 ? tr.propDealsDone(l.deals) : tr.propDealsAndTrust(l.deals, '${l.trust}'), perkOf(l.level), i <= at, i == at),
        ],
        const Gap(16),
        FlowLabel(tr.propWhatCounts),
        counts(PhosphorIconsFill.checkCircle, tr.propCountsNoDispute, AppColors.success),
        counts(PhosphorIconsFill.checkCircle, tr.propCountsBoth, AppColors.success),
        counts(PhosphorIconsFill.xCircle, tr.propNotSmall(naira(d.minDeal)), AppColors.grey600),
        counts(PhosphorIconsFill.xCircle, tr.propNotSamePerson(d.samePersonPerYear), AppColors.grey600),
      ],
    );
  }
}
