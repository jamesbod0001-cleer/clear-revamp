import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Cleer Levels. Route: LevelsRoute (/profile/levels).
/// Level is computed server-side (User.level, User.completedCount) — see HANDOFF v4.
enum CleerLevel { bronze, silver, gold, platinum }

class LevelSpec {
  const LevelSpec(this.level, this.name, this.requirement, this.threshold, this.perks, this.bg, this.fg);
  final CleerLevel level;
  final String name;
  final String requirement;
  final int threshold;
  final List<String> perks;
  final Color bg;
  final Color fg;
}

const levelSpecs = [
  LevelSpec(CleerLevel.bronze, 'Bronze', '1+ completed transaction', 1, ['Buyer protection', 'Standard support'], Color(0xFFF3DFCB), Color(0xFF7A4A1E)),
  LevelSpec(CleerLevel.silver, 'Silver', '25+ completed · 0 lost disputes', 25, ['Standard 24h auto-release', 'Fee cashback 10%', 'Silver badge'], Color(0xFFE5E6E5), Color(0xFF2E342E)),
  LevelSpec(CleerLevel.gold, 'Gold', '50+ completed · ID verified', 50, ['12h auto-release', 'Fee cashback 25%', 'Priority support', 'Featured storefront'], Color(0xFFFBE7B0), Color(0xFF7A5A00)),
  LevelSpec(CleerLevel.platinum, 'Platinum', '200+ completed · business verified', 200, ['Lowest fees', 'Account manager', 'Same-day dispute decisions'], Color(0xFFE0E5EE), Color(0xFF030551)),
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
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(title: const Text('Cleer Levels'), backgroundColor: const Color(0xFFF6F7F9)),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF424742), Color(0xFF1C211C)], begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              CircleAvatar(radius: 26, backgroundColor: cur.bg, child: PhosphorIcon(PhosphorIcons.medal(PhosphorIconsStyle.fill), color: cur.fg)),
              const Gap(12),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Your level', style: context.typo.bodySmall.copyWith(color: context.color.grey300)),
                Text(cur.name, style: context.typo.headlineSmall.copyWith(color: Colors.white)),
              ]),
            ]),
            const Gap(14),
            ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: progress, minHeight: 8, color: const Color(0xFFE8A317), backgroundColor: Colors.white12)),
            const Gap(6),
            Text(next == null ? 'Top level reached' : '$completed of ${next.threshold} completed · ${next.threshold - completed} more to ${next.name}',
                style: context.typo.bodySmall.copyWith(color: context.color.grey300)),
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
                Text(j < i ? 'Unlocked' : j == i ? 'You’re here' : j == i + 1 ? '${l.threshold - completed} to go' : 'Locked', style: context.typo.bodySmall),
              ]),
              const Gap(10),
              Wrap(spacing: 6, runSpacing: 6, children: [for (final p in l.perks) Chip(label: Text(p), visualDensity: VisualDensity.compact)]),
            ]),
          ),
          const Gap(10),
        ],
      ]),
    );
  }
}
