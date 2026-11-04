import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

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

final levelSpecs = [
  LevelSpec(CleerLevel.bronze, tr.bronze, tr.t1CompletedTransaction, 1, [tr.buyerProtection, tr.standardSupport], AppColors.successLight, AppColors.green800),
  LevelSpec(CleerLevel.silver, tr.silver, tr.t25Completed0LostDisputes, 25, [tr.standard24hAutoRelease, tr.feeCashback10, tr.silverBadge], AppColors.blue100, AppColors.secondary),
  LevelSpec(CleerLevel.gold, tr.gold, tr.t50CompletedIdVerified, 50, [tr.t12hAutoRelease, tr.feeCashback25, tr.prioritySupport, tr.featuredStorefront], AppColors.primary, AppColors.secondary),
  LevelSpec(CleerLevel.platinum, tr.platinum, tr.t200CompletedBusinessVerified, 200, [tr.lowestFees, tr.accountManager, tr.sameDayDisputeDecisions], AppColors.secondary, AppColors.primary),
];

class LevelsScreen extends StatelessWidget {
  const LevelsScreen({super.key, required this.current, required this.completed});
  final CleerLevel current;
  final int completed;

  @override
  Widget build(BuildContext context) {
    final i = levelSpecs.indexWhere((l) => l.level == current);
    final cur = levelSpecs[i];
    final next = i + 1 < levelSpecs.length ? levelSpecs[i + 1] : null;
    final progress = next == null ? 1.0 : (completed / next.threshold).clamp(0.0, 1.0);
    return Scaffold(
      backgroundColor: context.color.background,
      appBar: AppBar(title: Text(tr.cleerLevels), backgroundColor: context.color.background),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [context.color.secondary, context.color.blue900], begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              CircleAvatar(radius: 26, backgroundColor: cur.bg, child: PhosphorIcon(PhosphorIcons.medal(PhosphorIconsStyle.fill), color: cur.fg)),
              const Gap(12),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.yourLevel, style: context.typo.bodySmall.copyWith(color: context.color.blue200)),
                Text(cur.name, style: context.typo.headlineSmall.copyWith(color: context.color.background)),
              ]),
            ]),
            const Gap(14),
            ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: progress, minHeight: 8, color: context.color.primary, backgroundColor: context.color.blue700)),
            const Gap(6),
            Text(next == null ? tr.topLevelReached : tr.ofCompletedMoreTo('${completed}', '${next.threshold}', '${next.threshold - completed}', '${next.name}'),
                style: context.typo.bodySmall.copyWith(color: context.color.blue200)),
          ]),
        ),
        const Gap(16),
        for (final (j, l) in levelSpecs.indexed) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.color.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: j == i ? context.color.secondary : context.color.outline, width: 2),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                CircleAvatar(radius: 18, backgroundColor: l.bg, child: PhosphorIcon(PhosphorIcons.medal(PhosphorIconsStyle.fill), size: 18, color: l.fg)),
                const Gap(10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(l.name, style: context.typo.titleSmall), Text(l.requirement, style: context.typo.bodySmall)])),
                Text(j < i ? tr.unlocked : j == i ? tr.youReHere : j == i + 1 ? tr.toGo('${l.threshold - completed}') : tr.locked, style: context.typo.bodySmall),
              ]),
              const Gap(10),
              Wrap(spacing: 6, runSpacing: 6, children: [for (final p in l.perks) Chip(label: Text(p, style: context.typo.bodySmall.copyWith(color: context.color.secondary)), backgroundColor: context.color.green100, side: BorderSide.none, visualDensity: VisualDensity.compact)]),
            ]),
          ),
          const Gap(10),
        ],
      ]),
    );
  }
}
