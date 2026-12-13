import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_core/models/v5/v5_models.dart' show KycTier, StorefrontEligibility;
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Cleer Levels. Route: LevelsRoute (/profile/levels).
/// Level is computed server-side (User.level, User.completedCount) — see HANDOFF v4.
enum CleerLevel { bronze, silver, gold, platinum }

class LevelSpec {
  LevelSpec(this.level, this.name, this.requirement, this.threshold, this.perks, this.bg, this.fg);
  final CleerLevel level;
  final String name;
  final String requirement;
  final int threshold;
  final List<String> perks;
  final Color bg;
  final Color fg;
}

/// Built on each read, so a language change shows at once on Levels, Profile and Home.
/// Bronze needs 1+ completed transaction, as in the prototype and on the server (shared/trust.ts computeLevel):
/// with no completed transaction a customer has no level yet.
List<LevelSpec> get levelSpecs {
  // Only what Cleer really does for each level: the buyer check time and the fee back (shared/rules.ts
  // inspection.goldMs, fees.cashback), the level badge on the seller's shop, and for Gold and Platinum a place at
  // the front of the staff support queue (RULES.support.priorityLevels). Perks that are not built (lower fees, an
  // account manager, a featured shop, faster dispute decisions) are not promised here.
  final std = tr.lvAutoRelease(CleerRules.inspectionStandard.inHours), fast = tr.lvAutoRelease(CleerRules.inspectionGold.inHours);
  final silverBack = tr.lvFeeBack((CleerRules.silverCashbackRate * 100).round()), goldBack = tr.lvFeeBack((CleerRules.goldCashbackRate * 100).round());
  return [
    LevelSpec(CleerLevel.bronze, tr.bronze, tr.t1CompletedTransaction, 1, [tr.buyerProtection, tr.standardSupport], AppColors.successLight, AppColors.green800),
    LevelSpec(CleerLevel.silver, tr.silver, tr.t25Completed0LostDisputes, 25, [std, silverBack, tr.silverBadge], AppColors.blue100, AppColors.secondary),
    LevelSpec(CleerLevel.gold, tr.gold, tr.t50CompletedIdVerified, 50, [fast, goldBack, tr.lvPrioritySupport, tr.lvGoldBadge], AppColors.primary, AppColors.secondary),
    LevelSpec(CleerLevel.platinum, tr.platinum, tr.t200CompletedBusinessVerified, 200, [fast, goldBack, tr.lvPrioritySupport, tr.lvPlatinumBadge], AppColors.brandDeep, AppColors.white),
  ];
}

/// The level the backend holds for this customer (amplify/functions/shared/trust.ts computeLevel). The completed
/// count alone is not enough: Silver needs no lost disputes, Gold a verified ID, Platinum a verified business.
/// Null until the first completed transaction: there is no level yet.
CleerLevel? cleerLevelFor({required int completed, required int lostDisputes, required KycTier tier}) {
  if (completed < 1) return null;
  if (completed >= 200 && tier == KycTier.business) return CleerLevel.platinum;
  if (completed >= 50 && tier != KycTier.phone) return CleerLevel.gold;
  if (completed >= 25 && lostDisputes == 0) return CleerLevel.silver;
  return CleerLevel.bronze;
}

/// [tier] comes from the account limit; until that has loaded, the eligibility answer says whether the ID is verified.
CleerLevel? cleerLevelOf(StorefrontEligibility? eligibility, KycTier? tier) => cleerLevelFor(
      completed: eligibility?.completedCount ?? 0,
      lostDisputes: eligibility?.lostDisputes ?? 0,
      tier: tier ?? (eligibility?.ninVerified == true ? KycTier.nin : KycTier.phone),
    );

class LevelsScreen extends StatelessWidget {
  const LevelsScreen({super.key, required this.current, required this.completed});
  /// Null before the first completed transaction: no level yet, Bronze is the next one.
  final CleerLevel? current;
  final int completed;

  @override
  Widget build(BuildContext context) {
    final specs = levelSpecs;
    final i = specs.indexWhere((l) => l.level == current);
    final cur = i < 0 ? null : specs[i];
    final next = i + 1 < specs.length ? specs[i + 1] : null;
    final progress = next == null ? 1.0 : (completed / next.threshold).clamp(0.0, 1.0);
    return Scaffold(
      backgroundColor: context.color.background,
      appBar: AppBar(title: Text(tr.cleerLevels), backgroundColor: context.color.background),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: HeroCard.decoration(radius: 22),
          child: OnMint(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              CircleAvatar(radius: 26, backgroundColor: AppColors.onHeroTile, child: PhosphorIcon(PhosphorIconsFill.medal, color: AppColors.onHero)),
              const Gap(12),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.yourLevel, style: context.typo.bodySmall.copyWith(color: AppColors.onHeroSoft)),
                Text(cur?.name ?? tr.levelNoneYet, style: context.typo.headlineSmall.copyWith(color: AppColors.onHero)),
              ]),
            ]),
            const Gap(14),
            ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: progress, minHeight: 8, color: AppColors.onHero, backgroundColor: AppColors.onHeroFaint)),
            const Gap(6),
            Text(next == null ? tr.topLevelReached : cur == null ? tr.levelFirstTransactionToBronze : completed >= next.threshold ? next.requirement : tr.ofCompletedMoreTo('${completed}', '${next.threshold}', '${next.threshold - completed}', '${next.name}'),
                style: context.typo.bodySmall.copyWith(color: AppColors.onHeroSoft)),
          ])),
        ),
        const Gap(16),
        for (final (j, l) in specs.indexed) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.color.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: j == i ? AppColors.brandDeep : context.color.outline, width: 2),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                CircleAvatar(radius: 18, backgroundColor: l.bg, child: PhosphorIcon(PhosphorIconsFill.medal, size: 18, color: l.fg)),
                const Gap(10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(l.name, style: context.typo.titleSmall), Text(l.requirement, style: context.typo.bodySmall)])),
                Text(j < i ? tr.unlocked : j == i ? tr.youReHere : j == i + 1 && completed < l.threshold ? tr.toGo('${l.threshold - completed}') : tr.locked, style: context.typo.bodySmall),
              ]),
              const Gap(10),
              Wrap(spacing: 6, runSpacing: 6, children: [for (final p in l.perks) Chip(label: Text(p, style: context.typo.bodySmall.copyWith(color: context.color.secondary)), backgroundColor: context.color.green100, side: BorderSide.none, visualDensity: VisualDensity.compact)]),
            ]),
          ),
          const Gap(10),
        ],
        Text(tr.levelsFairPlayNote, style: context.typo.bodySmall.copyWith(color: context.color.blue400)),
      ]),
    );
  }
}
