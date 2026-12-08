import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_xtra.dart';
import 'package:cleer/domain/providers/trust/trust_history_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show runGrowth;
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/ui/trust/trust_band_ui.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/config/trust_bands.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

const _ink = AppColors.grey1000;
const _muted = AppColors.grey700;
const _up = AppColors.green850;
const _down = AppColors.error;

/// The Trust Score page: the score in its band's colour, how it moved, the bands and what each means, the latest
/// changes, and, after a drop, how to get back and "Ask for a review".
final trustViewProvider = FutureProvider.autoDispose<TrustHistory>((ref) async {
  if (ref.watch(guestModeProvider)) return XtraSample.trustHistory();
  return ref.watch(trustHistoryProvider.future);
});

class ScoreHistoryScreen extends ConsumerWidget {
  const ScoreHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final history = ref.watch(trustViewProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.trustScoreHeading)),
      body: SafeArea(
        child: history.when(
          loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
          error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(userErrorText(e)))),
          data: (h) {
            final score = h.score;
            final band = TrustBands.of(score, hasHistory: h.changes.isNotEmpty || (score ?? 0) > 0);
            final look = trustBandLook(band);
            final now = DateTime.now();
            final changes = [for (final c in h.changes) (c.createdAt, c.points)];
            final week = TrustMove.since(score ?? 0, changes, now.subtract(const Duration(days: 7)));
            final month = TrustMove.since(score ?? 0, changes, now.subtract(const Duration(days: 30)));
            final move = week.delta != 0 ? week : month;
            final dropped = score != null && move.delta < 0;
            final target = move.droppedBand ? move.bandBefore : TrustBands.above(band);
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(score == null ? '–' : '$score', key: const ValueKey('trust-score-number'), style: context.typo.headlineLarge.copyWith(color: look.color, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(l10n.yourTrustScore, style: context.typo.bodyMedium.copyWith(color: _muted)),
                      Row(children: [
                        PhosphorIcon(look.icon, size: 16, color: look.color),
                        const SizedBox(width: 4),
                        Text(look.label, style: context.typo.titleSmall.copyWith(color: look.color)),
                      ]),
                      if (score != null && move.delta != 0)
                        Text(
                          key: const ValueKey('trust-move'),
                          [
                            move == week
                                ? (move.delta > 0 ? tr.xtraTrustUpWeek('${move.delta}') : tr.xtraTrustDownWeek('${-move.delta}'))
                                : (move.delta > 0 ? tr.xtraTrustUpMonth('${move.delta}') : tr.xtraTrustDownMonth('${-move.delta}')),
                            if (move.droppedBand) tr.xtraTrustWas(trustBandLook(move.bandBefore).label),
                          ].join(' · '),
                          style: context.typo.bodySmall.copyWith(fontWeight: FontWeight.w600, color: move.delta > 0 ? _up : _down),
                        ),
                    ]),
                  ),
                ]),
                if (score != null) ...[const SizedBox(height: 14), TrustBandScale(score: score)],
                const SizedBox(height: 18),
                if (dropped) ...[
                  Text(tr.xtraTrustWhatChanged, style: context.typo.titleSmall.copyWith(color: _ink)),
                  const SizedBox(height: 8),
                  for (final c in h.changes.take(3)) _ChangeTile(change: c),
                  if (target != null) ...[
                    const SizedBox(height: 10),
                    Text(tr.xtraTrustGetBack(trustBandLook(target).label), style: context.typo.titleSmall.copyWith(color: _ink)),
                    const SizedBox(height: 8),
                    for (final (i, tip) in [
                      (tr.xtraTrustTip1, tr.xtraTrustTip1Body),
                      (tr.xtraTrustTip2, tr.xtraTrustTip2Body),
                      (tr.xtraTrustTip3, tr.xtraTrustTip3Body),
                    ].indexed)
                      _Tip(n: i + 1, title: tip.$1, body: tip.$2),
                  ],
                  const SizedBox(height: 8),
                  _AskReview(),
                  const SizedBox(height: 22),
                ],
                Text(tr.xtraBandsTitle, style: context.typo.titleSmall.copyWith(color: _ink)),
                const SizedBox(height: 8),
                TrustBandsLegend(current: band),
                Text(tr.xtraBandsColourNote, style: context.typo.bodySmall.copyWith(color: _muted, height: 1.4)),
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
                        PhosphorIcon(PhosphorIconsBold.listBullets, size: 18, color: AppColors.brandDeep),
                        const SizedBox(width: 10),
                        Expanded(child: Text(l10n.scoreHistoryViewAll, style: context.typo.bodyLink)),
                        Text(l10n.scoreHistoryChanges(h.changes.length), style: context.typo.bodySmall.copyWith(color: _muted)),
                      ]),
                    ),
                  ),
                ],
                if (!dropped) ...[const SizedBox(height: 8), _AskReview()],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip({required this.n, required this.title, required this.body});
  final int n;
  final String title, body;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(radius: 12, backgroundColor: AppColors.brandTint, child: Text('$n', style: context.typo.labelSmall.copyWith(fontWeight: FontWeight.w700, color: AppColors.brandDeep))),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: _ink)),
              Text(body, style: context.typo.bodySmall.copyWith(color: _muted, height: 1.4)),
            ]),
          ),
        ]),
      );
}

/// "Think a change is wrong? Ask for a review": a person at Cleer looks at the score's changes.
class _AskReview extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr.xtraTrustReviewPrompt, style: context.typo.bodySmall.copyWith(color: AppColors.grey800, height: 1.4)),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const ValueKey('trust-ask-review'),
            onPressed: () => guestGuard(context, ref, () => askTrustReview(context, ref)),
            child: Text(tr.xtraTrustAskReview),
          ),
        ]),
      );
}

/// Asks for the note, then opens a review with a person (growth action trustReviewRequest).
Future<void> askTrustReview(BuildContext context, WidgetRef ref) async {
  final text = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (_) => const _ReviewSheet(),
  );
  if (text == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await runGrowth(ref.read(growthRepositoryProvider), 'trustReviewRequest', {'note': text.trim()});
    messenger.showSnackBar(SnackBar(content: Text(tr.xtraTrustReviewSent)));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(userErrorText(e))));
  }
}

/// Prototype "Score History" (sh2): every change, grouped by day, newest first.
class ScoreChangesScreen extends ConsumerWidget {
  const ScoreChangesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final history = ref.watch(trustViewProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.scoreHistory)),
      body: SafeArea(
        child: history.when(
          loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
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

class _ReviewSheet extends HookWidget {
  const _ReviewSheet();
  @override
  Widget build(BuildContext context) {
    final note = useTextEditingController();
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.xtraTrustReviewTitle, style: context.typo.titleMedium),
        const SizedBox(height: 6),
        Text(tr.xtraTrustReviewBody, style: context.typo.bodySmall.copyWith(color: _muted, height: 1.4)),
        const SizedBox(height: 12),
        TextField(key: const ValueKey('trust-review-note'), controller: note, maxLines: 3, maxLength: 500, decoration: InputDecoration(hintText: tr.xtraTrustReviewHint)),
        const SizedBox(height: 8),
        FilledButton(key: const ValueKey('trust-review-send'), onPressed: () => Navigator.of(context).pop(note.text), child: Text(tr.xtraTrustReviewSend)),
      ]),
    );
  }
}
