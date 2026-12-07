import 'package:cleer/domain/providers/trust/trust_history_provider.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

const _ink = AppColors.grey1000;
const _muted = AppColors.grey700;
const _up = AppColors.green850;
const _down = AppColors.error;

/// Prototype "Trust Score" (sh1): the score, what it means, and the latest changes with "View All".
class ScoreHistoryScreen extends ConsumerWidget {
  const ScoreHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final history = ref.watch(trustHistoryProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.trustScoreHeading)),
      body: SafeArea(
        child: history.when(
          loading: () => const Center(child: CircularProgressIndicator(color: AppColors.secondary)),
          error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(userErrorText(e)))),
          data: (h) => ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              Row(children: [
                Expanded(child: Text(l10n.yourTrustScore, style: context.typo.bodyLarge.copyWith(color: _ink))),
                Text(h.score == null ? '–' : '${h.score}', style: context.typo.headlineSmall.copyWith(color: _up, fontWeight: FontWeight.w600)),
              ]),
              const SizedBox(height: 24),
              Text(l10n.trustScoreWhatIsTitle, style: context.typo.titleSmall.copyWith(color: _ink)),
              const SizedBox(height: 8),
              Text(l10n.trustScoreWhatIsBody, style: context.typo.bodyMedium.copyWith(color: AppColors.grey800, height: 1.45)),
              const SizedBox(height: 24),
              Text(l10n.scoreHistory, style: context.typo.titleSmall.copyWith(color: _ink)),
              const SizedBox(height: 8),
              if (h.changes.isEmpty)
                const _EmptyChanges()
              else ...[
                for (final c in h.changes.take(2)) _ChangeTile(change: c),
                InkWell(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ScoreChangesScreen())),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Row(children: [
                      PhosphorIcon(PhosphorIconsBold.listBullets, size: 18, color: context.color.blue700),
                      const SizedBox(width: 10),
                      Expanded(child: Text(l10n.scoreHistoryViewAll, style: context.typo.bodyLink)),
                      Text(l10n.scoreHistoryChanges(h.changes.length), style: context.typo.bodySmall.copyWith(color: _muted)),
                    ]),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Prototype "Score History" (sh2): every change, grouped by day, newest first.
class ScoreChangesScreen extends ConsumerWidget {
  const ScoreChangesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final history = ref.watch(trustHistoryProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.scoreHistory)),
      body: SafeArea(
        child: history.when(
          loading: () => const Center(child: CircularProgressIndicator(color: AppColors.secondary)),
          error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(userErrorText(e)))),
          data: (h) {
            if (h.changes.isEmpty) {
              return ListView(padding: const EdgeInsets.all(20), children: const [_EmptyChanges()]);
            }
            final children = <Widget>[];
            String? currentDay;
            for (final c in h.changes) {
              final day = _dayLabel(context, c.createdAt);
              if (day != currentDay) {
                currentDay = day;
                children.add(Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 8),
                  child: Text(day, style: context.typo.titleSmall.copyWith(color: _ink)),
                ));
              }
              children.add(_ChangeTile(change: c));
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              children: [
                Text(l10n.scoreHistoryCurrent('${h.score ?? '–'}'), style: context.typo.bodyMedium.copyWith(color: _up, fontWeight: FontWeight.w600)),
                ...children,
              ],
            );
          },
        ),
      ),
    );
  }
}

String _dayLabel(BuildContext context, DateTime t) {
  final l10n = AppLocalizations.of(context)!;
  final now = DateTime.now();
  bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
  if (sameDay(t, now)) return l10n.dayToday;
  if (sameDay(t, now.subtract(const Duration(days: 1)))) return l10n.dayYesterday;
  return DateFormat('d MMM yyyy').format(t);
}

class _ChangeTile extends StatelessWidget {
  const _ChangeTile({required this.change});

  final TrustChange change;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final up = change.points >= 0;
    final color = up ? _up : _down;
    final signed = '${up ? '+' : '−'}${change.points.abs()}';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.outline),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        PhosphorIcon(up ? PhosphorIconsBold.arrowUp : PhosphorIconsBold.arrowDown, size: 20, color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(up ? l10n.scoreIncrease : l10n.scoreDeduction, style: context.typo.bodyLarge.copyWith(color: _ink, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text('${change.heading} · ${DateFormat('h:mm a').format(change.createdAt)}',
                style: context.typo.bodySmall.copyWith(color: AppColors.grey600, height: 1.35)),
            const SizedBox(height: 4),
            Text(l10n.scorePointsLine(signed, '${change.scoreAfter}'), style: context.typo.bodySmall.copyWith(color: color, fontWeight: FontWeight.w600)),
          ]),
        ),
      ]),
    );
  }
}

class _EmptyChanges extends StatelessWidget {
  const _EmptyChanges();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(children: [
        Container(
          width: 96,
          height: 96,
          decoration: const BoxDecoration(color: AppColors.surfaceSoft, shape: BoxShape.circle),
          child: const Center(child: PhosphorIcon(PhosphorIconsFill.clockCounterClockwise, size: 46, color: AppColors.grey800)),
        ),
        const SizedBox(height: 16),
        Text(l10n.noScoreChangesYet, textAlign: TextAlign.center, style: context.typo.bodyLarge.copyWith(color: _ink, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text(l10n.scoreChangesEmptyBody, textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: _muted)),
      ]),
    );
  }
}
