import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer_core/models/agreement/agreement.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/ui/agreements/agreements/state/agreements_state.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'agreements_view_model.g.dart';

@Riverpod(keepAlive: true)
class AgreementsViewModel extends _$AgreementsViewModel {
  @override
  AgreementsState build() => const AgreementsState();

  void setTabIndex(int index) => state = state.copyWith(selectedTabIndex: index);
  void setFilter(OngoingAgreementFilter filter) => state = state.copyWith(ongoingFilter: filter);
  void setSearchQuery(String q) => state = state.copyWith(searchQuery: q.trim());

  /// Opened from the bottom bar: the whole list again, not a filter left over from a Home shortcut.
  void openFromTab() => state = state.copyWith(ongoingFilter: OngoingAgreementFilter.all);

  /// Used by the Home summary counters to deep-link into a filtered list.
  void openWithFilter(OngoingAgreementFilter filter) =>
      state = state.copyWith(selectedTabIndex: 0, ongoingFilter: filter, searchQuery: '');
}

@riverpod
Future<List<Agreement>> agreementsScreenList(Ref ref) async {
  final filter = ref.watch(agreementsViewModelProvider.select((s) => s.ongoingFilter));
  final query = ref.watch(agreementsViewModelProvider.select((s) => s.searchQuery)).toLowerCase();
  final agreements = await ref.watch(userOngoingAgreementsProvider.future);
  final user = ref.watch(userProfileProvider).value;

  final List<Agreement> base = switch (filter) {
    OngoingAgreementFilter.all => agreements,
    OngoingAgreementFilter.needsAction => ref.watch(needsActionAgreementsProvider),
    OngoingAgreementFilter.awaitingOtherParty => ref.watch(awaitingOtherPartyAgreementsProvider),
    OngoingAgreementFilter.sending => agreements.where((a) => a.isSentBy(user)).toList(),
    OngoingAgreementFilter.receiving => agreements.where((a) => a.isReceivedBy(user)).toList(),
    OngoingAgreementFilter.disputed => agreements.where((a) => a.isDisputed).toList(),
  };

  if (query.isEmpty) return base;
  return base.where((a) {
    final other = a.counterpartyName(user).toLowerCase();
    return a.description.toLowerCase().contains(query) ||
        a.shortCode.toLowerCase().contains(query) ||
        other.contains(query);
  }).toList();
}
