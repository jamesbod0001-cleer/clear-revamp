import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/ui/agreements/agreements/view_model/agreements_view_model.dart';
import 'package:cleer/ui/agreements/agreements/widgets/agreement_card.dart';
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Every closed page, including cancelled and declined agreements, read once while a search is open. Kept apart from
/// the words searched: each pause in typing used to read every closed page from the server again.
final closedAgreementsAllProvider = FutureProvider.autoDispose<List<Agreement>>((ref) async {
  if (ref.watch(guestModeProvider)) return SampleData.completedAgreements;
  final repository = ref.watch(agreementRepositoryProvider);
  final rows = <Agreement>[];
  dynamic next;
  do {
    final page = (await repository.getUserCompletedAgreements(nextRequest: next)).getOrThrow();
    rows.addAll(page.items);
    if (!page.hasNextPage || page.nextRequest == null || !ref.mounted) break;
    next = page.nextRequest;
  } while (true);
  return rows;
});

/// Search every closed page rather than just loaded rows. The pages are read once; each search only filters them.
final closedAgreementSearchProvider = FutureProvider.autoDispose.family<List<Agreement>, String>((ref, query) async {
  final me = ref.watch(userProfileProvider).value;
  final q = query.trim().toLowerCase();
  final rows = await ref.watch(closedAgreementsAllProvider.future);
  return rows.where((a) => a.description.toLowerCase().contains(q) || a.shortCode.toLowerCase().contains(q) || a.counterpartyName(me).toLowerCase().contains(q)).toList()
    ..sort((a, b) => (b.createdAt ?? DateTime(1970)).compareTo(a.createdAt ?? DateTime(1970)));
});

class CompletedAgreementsView extends ConsumerWidget {
  const CompletedAgreementsView({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = ref.watch(agreementsViewModelProvider.select((s) => s.searchQuery));
    final page = ref.watch(userCompletedAgreementsProvider);
    final rows = query.isEmpty ? page.whenData((p) {
      final sorted = [...p.items]..sort((a, b) => (b.createdAt ?? DateTime(1970)).compareTo(a.createdAt ?? DateTime(1970)));
      return sorted;
    }) : ref.watch(closedAgreementSearchProvider(query));
    final loadingMore = page.value?.hasNextPage == true && query.isEmpty;
    return Column(children: [
      Expanded(child: rows.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        error: (e, _) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: Text(failureText(e), textAlign: TextAlign.center)), TextButton(onPressed: () {
          ref.invalidate(userCompletedAgreementsProvider); ref.invalidate(closedAgreementsAllProvider); ref.invalidate(closedAgreementSearchProvider(query));
        }, child: Text(tr.tryAgain))])),
        data: (items) => ListView.separated(
          padding: const EdgeInsets.only(top: 12, bottom: 24),
          itemCount: items.length + (items.isEmpty ? 1 : 0) + (loadingMore ? 1 : 0),
          separatorBuilder: (_, _) => const SizedBox(height: 16),
          itemBuilder: (context, index) {
            if (items.isEmpty && index == 0) return Padding(padding: const EdgeInsets.all(24), child: Text(query.isEmpty ? tr.noCompletedAgreementsYet : tr.nothingMatchesThat, textAlign: TextAlign.center));
            if (index >= items.length) return Center(child: TextButton(onPressed: () async { try { await ref.read(userCompletedAgreementsProvider.notifier).loadMore(); } catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))); } }, child: Text(tr.loadMoreAgreements)));
            return AgreementCard(agreement: items[index], isLast: index == items.length - 1);
          },
        ),
      )),
    ]);
  }
}
