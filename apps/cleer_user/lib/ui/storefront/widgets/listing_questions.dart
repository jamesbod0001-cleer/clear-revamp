import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

typedef PublicQuestion = ({String question, String answer, String askedBy});
typedef SellerQuestion = ({String id, String listingId, String listingTitle, String question, String? answer});

/// Answered, visible questions for a listing. Public: works signed out.
final publicQuestionsProvider = FutureProvider.autoDispose.family<List<PublicQuestion>, String>((ref, listingId) async {
  final rows = await runPublic(ref.watch(growthRepositoryProvider), 'listingQuestions', {'listingId': listingId});
  return [for (final q in (rows as List? ?? const [])) (question: '${q['question']}', answer: '${q['answer']}', askedBy: '${q['askedBy']}')];
});

/// The seller's questions, unanswered first. Pass a shop id when answering as that shop's staff; null is my own shop.
final sellerQuestionsProvider = FutureProvider.autoDispose.family<List<SellerQuestion>, String?>((ref, asStoreId) async {
  final r = await ref.watch(storefrontRepositoryProvider).action('myListingQuestions', {'asStoreId': ?asStoreId});
  final data = r.getOrThrow();
  return [
    for (final q in (data['questions'] as List? ?? const []))
      (id: '${q['id']}', listingId: '${q['listingId']}', listingTitle: '${q['listingTitle'] ?? ''}', question: '${q['question']}', answer: q['answer'] as String?),
  ];
});

Future<bool> _storeAction(BuildContext context, WidgetRef ref, String action, Map<String, dynamic> payload, String ok) async {
  final r = await ref.read(storefrontRepositoryProvider).action(action, payload);
  if (!context.mounted) return false;
  return r.fold((_) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok)));
    return true;
  }, (e) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
    return false;
  });
}

/// Bottom sheet from a listing card: public answers, then an ask box for buyers or an answer box for the owner.
class ListingQuestionsSheet extends HookConsumerWidget {
  const ListingQuestionsSheet({super.key, required this.listingId, required this.title, required this.ownerId});
  final String listingId, title, ownerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOwner = ref.watch(userProfileProvider).value?.id == ownerId;
    final answered = ref.watch(publicQuestionsProvider(listingId));
    final text = useTextEditingController();
    final sending = useState(false);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr.qaTitle(title), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
          const Gap(12),
          Flexible(
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (isOwner) SellerQuestionsList(listingId: listingId),
                answered.when(
                  loading: () => const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep))),
                  error: (e, _) => Text(failureText(e)),
                  data: (rows) => rows.isEmpty
                      ? Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(tr.qaNone, style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.grey600)))
                      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final q in rows) _AnsweredTile(q: q)]),
                ),
              ]),
            ),
          ),
          if (!isOwner) ...[
            const Gap(12),
            TextField(
              controller: text,
              maxLength: 300,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(hintText: tr.qaAskHint, counterText: ''),
            ),
            const Gap(6),
            Text(tr.qaAskHelp, style: const TextStyle(fontSize: 11, height: 1.4, color: AppColors.grey600)),
            const Gap(10),
            KitPrimaryButton(
              label: tr.qaSend,
              navy: true,
              onPressed: sending.value
                  ? null
                  : () {
                      // Signed out: create an account or log in, then come back to this item.
                      final here = GoRouter.of(context).routerDelegate.currentConfiguration.uri;
                      accountGuard(context, ref, () async {
                        if (text.text.trim().length < 4) return;
                        sending.value = true;
                        final ok = await _storeAction(context, ref, 'askQuestion', {'listingId': listingId, 'question': text.text.trim()}, tr.qaSent);
                        sending.value = false;
                        if (ok) text.clear();
                      }, redirectTo: here.replace(queryParameters: {...here.queryParameters, 'listing': listingId}).toString());
                    },
            ),
          ],
        ]),
      ),
    );
  }
}

class _AnsweredTile extends StatelessWidget {
  const _AnsweredTile({required this.q});
  final PublicQuestion q;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(q.question, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.4, color: AppColors.grey1000)),
          const Gap(4),
          Text(q.answer, style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.grey800)),
          const Gap(4),
          Text(tr.qaAskedBy(q.askedBy), style: const TextStyle(fontSize: 11, color: AppColors.grey600)),
        ]),
      );
}

/// The seller's unanswered questions, with an answer box and Hide. Pass a listing to show only that one's.
class SellerQuestionsList extends ConsumerWidget {
  const SellerQuestionsList({super.key, this.listingId, this.asStoreId});
  final String? listingId, asStoreId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(sellerQuestionsProvider(asStoreId));
    return all.when(
      loading: () => const SizedBox.shrink(),
      error: (e, _) => Text(failureText(e)),
      data: (rows) {
        final open = rows.where((q) => q.answer == null && (listingId == null || q.listingId == listingId)).toList();
        if (open.isEmpty) return listingId == null ? Text(tr.qaInboxEmpty, style: const TextStyle(fontSize: 13, color: AppColors.grey600)) : const SizedBox.shrink();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr.qaToAnswer, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.amberStrong)),
          const Gap(8),
          for (final q in open) _AnswerBox(q: q, showListing: listingId == null, asStoreId: asStoreId),
          const Gap(6),
        ]);
      },
    );
  }
}

class _AnswerBox extends HookConsumerWidget {
  const _AnswerBox({required this.q, required this.showListing, this.asStoreId});
  final SellerQuestion q;
  final bool showListing;
  final String? asStoreId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = useTextEditingController();
    final busy = useState(false);
    // Ava's draft from this listing's own facts. It only fills the box: the seller reads it and posts it themselves.
    final drafted = useState(false);
    Future<void> suggest() async {
      busy.value = true;
      final r = await ref.read(storefrontRepositoryProvider).action('suggestAnswer', {'id': q.id, 'asStoreId': ?asStoreId});
      if (!context.mounted) return;
      busy.value = false;
      final draft = r.fold((data) => data['answer'], (e) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
        return false;
      });
      if (draft == false) return;
      if (draft is String && draft.trim().isNotEmpty) {
        text.text = draft.trim();
        drafted.value = true;
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.qaNoSuggestion)));
      }
    }

    Future<void> go(String action, Map<String, dynamic> p, String ok) async {
      busy.value = true;
      final done = await _storeAction(context, ref, action, {...p, 'asStoreId': ?asStoreId}, ok);
      busy.value = false;
      if (done) {
        ref.invalidate(sellerQuestionsProvider(asStoreId));
        ref.invalidate(publicQuestionsProvider(q.listingId));
      }
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.warningLight)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (showListing) Text(q.listingTitle, style: const TextStyle(fontSize: 11, color: AppColors.grey600)),
        Text(q.question, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.4, color: AppColors.grey1000)),
        const Gap(8),
        TextField(controller: text, maxLength: 500, minLines: 1, maxLines: 4, decoration: InputDecoration(hintText: tr.qaAnswerHint, counterText: '', isDense: true)),
        if (drafted.value) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr.qaSuggested, style: const TextStyle(fontSize: 11, height: 1.4, color: AppColors.grey600))),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const ValueKey('qa-suggest'),
            style: TextButton.styleFrom(minimumSize: const Size(0, 40), padding: EdgeInsets.zero),
            onPressed: busy.value ? null : suggest,
            icon: const Icon(Icons.auto_awesome_outlined, size: 16),
            label: Text(tr.qaSuggest),
          ),
        ),
        Row(children: [
          TextButton(style: TextButton.styleFrom(minimumSize: const Size(0, 40)), onPressed: busy.value ? null : () => go('hideQuestion', {'id': q.id}, tr.qaHidden), child: Text(tr.qaHide)),
          const Spacer(),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(96, 40)),
            onPressed: busy.value ? null : () { if (text.text.trim().length >= 2) go('answerQuestion', {'id': q.id, 'answer': text.text.trim()}, tr.qaAnswered); },
            child: Text(tr.qaAnswer),
          ),
        ]),
      ]),
    );
  }
}
