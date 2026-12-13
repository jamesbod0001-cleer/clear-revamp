import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'dart:async';

import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer/utils/riverpod_extensions.dart';
import 'package:cleer_core/models/milestone/milestone.dart';
import 'package:cleer_core/models/status_history/status_history.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer_core/utils/riverpod_extensions.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'milestone_provider.g.dart';

@Riverpod(keepAlive: true, retry: noRetry)
class AgreementMilestones extends _$AgreementMilestones {
  StreamSubscription? _updateSub;

  final _log = AmplifyLogger('AgreementMilestones');

  @override
  FutureOr<List<Milestone>> build(String agreementId) async {
    if (ref.watch(guestModeProvider)) return const [];
    final repository = ref.watch(milestoneRepositoryProvider);

    ref.listenForSubscriptionRecovery(
      onSyncRequired: () async {
        _log.info('🔄 Milestones Sync: Refreshing for $agreementId');
        final result = await repository.getMilestonesByAgreement(agreementId);
        result.fold(
          (list) => state = AsyncData(_sort(list)),
          (failure) => state = AsyncError(failure, StackTrace.current),
        );
      },
      onReconnectRequired: () => _setupSubscription(agreementId),
    );

    final userId = ref.watch(
      userProfileProvider.select((user) => user.value?.id),
    );
    if (userId == null) {
      return [];
    }

    _setupSubscription(agreementId);

    ref.onDispose(() => _updateSub?.cancel());

    final result = await repository.getMilestonesByAgreement(agreementId);
    if (ref.mounted) attachLiveRefresh(ref, () async {
      final value = (await repository.getMilestonesByAgreement(agreementId)).getOrThrow();
      if (ref.mounted) state = AsyncData(_sort(value));
    }, agreementId: agreementId, onError: (e, st) { if (ref.mounted && !state.hasValue) state = AsyncError(e, st); });
    return _sort(result.getOrThrow());
  }

  void _setupSubscription(String agreementId) {
    _updateSub?.cancel();
    _updateSub = ref
        .read(milestoneRepositoryProvider)
        .observeAgreementMilestonesUpdates(agreementId)
        .listen(
          (updatedItem) {
            final current = state.value ?? [];
            final newList = current
                .map((item) => item.id == updatedItem.id ? updatedItem : item)
                .toList();
            state = AsyncData(_sort(newList));
          },
          onError: (e) => _log.error('❌ Milestones Subscription Error', e),
        );
  }

  List<Milestone> _sort(List<Milestone> list) =>
      list..sort((a, b) => a.order.compareTo(b.order));
}

@Riverpod(retry: noRetry)
class MilestoneStatusHistory extends _$MilestoneStatusHistory {
  StreamSubscription? _createSub;
  final _log = AmplifyLogger('MilestoneStatusHistory');

  @override
  FutureOr<List<StatusHistory>> build(String milestoneId) async {
    ref.cacheFor(const Duration(minutes: 5));

    ref.listenForSubscriptionRecovery(
      onSyncRequired: () async {
        final result = await ref
            .read(milestoneRepositoryProvider)
            .getMilestoneStatusHistory(milestoneId);
        result.fold(
          (list) => state = AsyncData(_sort(list)),
          (failure) => state = AsyncError(failure, StackTrace.current),
        );
      },
      onReconnectRequired: () => _setupSubscription(milestoneId),
    );

    final userId = ref.watch(
      userProfileProvider.select((user) => user.value?.id),
    );
    if (userId == null) {
      return [];
    }

    _setupSubscription(milestoneId);

    ref.onDispose(() => _createSub?.cancel());

    final result = await ref
        .read(milestoneRepositoryProvider)
        .getMilestoneStatusHistory(milestoneId);
    // The live create event can be missed; re-read on any change and on the usual safety net.
    if (ref.mounted) attachLiveRefresh(ref, () async {
      final latest = (await ref.read(milestoneRepositoryProvider).getMilestoneStatusHistory(milestoneId)).getOrThrow();
      if (ref.mounted) state = AsyncData(_sort(latest));
    });
    return _sort(result.getOrThrow());
  }

  void _setupSubscription(String milestoneId) {
    _createSub?.cancel();
    _createSub = ref
        .read(milestoneRepositoryProvider)
        .observeMilestoneStatusHistoryCreates(milestoneId)
        .listen(
          (createdItem) {
            final current = state.value ?? [];
            // The same step can arrive from the live event and from a re-read: keep one.
            if (current.contains(createdItem)) return;
            state = AsyncData(_sort([...current, createdItem]));
          },
          onError: (e) => _log.error('❌ Milestone History Subscription Error', e),
        );
  }

  List<StatusHistory> _sort(List<StatusHistory> list) =>
      list..sort((a, b) => b.createdAt!.compareTo(a.createdAt!));
}
