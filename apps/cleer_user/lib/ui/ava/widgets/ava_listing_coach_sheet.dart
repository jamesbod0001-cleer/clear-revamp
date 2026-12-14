import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer_api/cleer_api.dart' show storefrontRepositoryProvider;
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// One turn with Ava: the draft so far and, when something is still missing, one question with answers to tap.
typedef CoachTurn = ({String draft, String? question, List<String> chips, bool done});

CoachTurn coachTurnOf(Object? json, {String fallback = ''}) {
  final j = json is Map ? json : const {};
  final q = j['question'];
  final text = q is Map && q['text'] is String && (q['text'] as String).trim().isNotEmpty ? (q['text'] as String).trim() : null;
  final draft = j['draft'] is String && (j['draft'] as String).trim().isNotEmpty ? (j['draft'] as String).trim() : fallback;
  return (draft: draft, question: text, chips: [for (final c in (q is Map ? q['chips'] as List? : null) ?? const []) if (c is String && c.trim().isNotEmpty) c.trim()], done: text == null);
}

/// Sends one turn to Ava. Server: storefront-action `avaListingTurn` (shared/ava-listing-coach.ts).
typedef ListingCoachService = Future<CoachTurn> Function(Map<String, dynamic> payload);

final listingCoachServiceProvider = Provider<ListingCoachService>((ref) => (payload) async {
      final r = await ref.read(storefrontRepositoryProvider).action('avaListingTurn', payload);
      return r.fold((json) => coachTurnOf(json, fallback: '${payload['draft'] ?? payload['description'] ?? ''}'), (f) => throw f);
    });

/// Ava rewrites a listing's description, then asks about what a buyer would still need to know, one short question
/// at a time. The seller taps an answer, types one or skips, and can use the description at any step.
/// Pops with the description to use, or nothing when closed.
class AvaListingCoachSheet extends HookConsumerWidget {
  const AvaListingCoachSheet({super.key, required this.title, this.description = '', required this.category});
  final String title, description, category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final turn = useState<CoachTurn?>(null);
    final answers = useState<List<Map<String, String?>>>(const []);
    final busy = useState(true);
    final error = useState<String?>(null);
    final typed = useTextEditingController();
    useListenable(typed);

    Future<void> ask(List<Map<String, String?>> given) async {
      busy.value = true;
      error.value = null;
      try {
        final next = await ref.read(listingCoachServiceProvider)({
          'title': title, 'description': description, 'category': category, 'answers': given,
          if (turn.value != null) 'draft': turn.value!.draft,
        });
        if (!context.mounted) return;
        answers.value = given;
        turn.value = next;
        typed.clear();
      } catch (e) {
        if (context.mounted) error.value = failureText(e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    useEffect(() {
      ask(const []);
      return null;
    }, const []);

    final t = turn.value;
    void answer(String? value) => ask([...answers.value, {'question': t!.question!, 'answer': value}]);
    final asked = answers.value.length;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          KitIconBox(PhosphorIconsFill.sparkle, size: 36),
          const Gap(10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.avaCoachTitle, style: context.typo.titleMedium),
              Text(tr.avaCoachSub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
            ]),
          ),
          IconButton(tooltip: tr.close, onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
        ]),
        const Gap(14),
        if (t == null && busy.value)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Column(children: [
              const CircularProgressIndicator(color: AppColors.brandDeep),
              const Gap(12),
              Text(tr.avaCoachWriting, style: context.typo.bodySmall),
            ]),
          ),
        if (t == null && !busy.value) ...[
          KitBanner(tone: KitTone.warn, text: error.value ?? tr.avaCoachUnavailable),
          const Gap(12),
          OutlinedButton(key: const Key('coach-retry'), onPressed: () => ask(const []), child: Text(tr.tryAgain)),
        ],
        if (t != null) ...[
          Text(tr.avaCoachDraftLabel, style: context.typo.labelMedium.copyWith(color: AppColors.grey600)),
          const Gap(6),
          KitCard(
            key: const Key('coach-draft'),
            color: AppColors.brandTint,
            borderColor: AppColors.brandTint,
            child: Text(t.draft.isEmpty ? tr.avaCoachNoDraft : t.draft, style: context.typo.bodyMedium.copyWith(height: 1.45)),
          ),
          const Gap(16),
          if (t.question != null) ...[
            Row(children: [
              Expanded(child: Text(t.question!, key: const Key('coach-question'), style: context.typo.titleSmall)),
              Text(tr.avaCoachCount(asked + 1, CleerRules.avaListingQuestions), style: context.typo.labelSmall.copyWith(color: AppColors.grey600)),
            ]),
            const Gap(10),
            if (t.chips.isNotEmpty)
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final chip in t.chips) KitChip(key: ValueKey('coach-chip-$chip'), label: chip, selected: false, onTap: busy.value ? null : () => answer(chip)),
              ]),
            const Gap(10),
            Row(children: [
              Expanded(
                child: TextField(
                  key: const Key('coach-answer'),
                  controller: typed,
                  enabled: !busy.value,
                  maxLength: 200,
                  textCapitalization: TextCapitalization.sentences,
                  onSubmitted: (v) => v.trim().isEmpty ? null : answer(v.trim()),
                  decoration: InputDecoration(hintText: tr.avaCoachTypeAnswer, counterText: ''),
                ),
              ),
              const Gap(8),
              IconButton.filled(
                key: const Key('coach-send'),
                tooltip: tr.send,
                onPressed: busy.value || typed.text.trim().isEmpty ? null : () => answer(typed.text.trim()),
                icon: busy.value ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.brandDeep)) : PhosphorIcon(PhosphorIconsBold.arrowUp, size: 18),
              ),
            ]),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(key: const Key('coach-skip'), onPressed: busy.value ? null : () => answer(null), child: Text(tr.avaCoachSkip)),
            ),
          ] else
            KitBanner(key: const Key('coach-done'), tone: KitTone.good, icon: PhosphorIconsFill.checkCircle, text: tr.avaCoachDone),
          if (error.value != null) ...[const Gap(8), KitBanner(tone: KitTone.warn, text: error.value!)],
          const Gap(12),
          KitPrimaryButton(key: const Key('coach-use'), label: tr.avaCoachUse, onPressed: t.draft.isEmpty ? null : () => Navigator.pop(context, t.draft)),
          const Gap(6),
          Text(tr.avaCoachNeverInvents, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
        ],
      ]),
    );
  }
}

/// Opens Ava's help for a listing description; gives the description to use, or null.
Future<String?> showAvaListingCoach(BuildContext context, {required String title, String description = '', required String category}) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      builder: (_) => AvaListingCoachSheet(title: title, description: description, category: category),
    );
