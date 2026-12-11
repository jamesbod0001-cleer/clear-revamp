import 'package:cleer/domain/policies/agreement_action_policy.dart';
import 'package:cleer/domain/policies/home_deal_summary.dart';
import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'dart:async';

import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/providers/milestone/milestone_provider.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer/utils/riverpod_extensions.dart';
import 'package:cleer_core/models/agreement/agreement.dart';
import 'package:cleer_core/models/agreement/agreement_enums.dart';
import 'package:cleer_core/models/paginated_list/paginated_list.dart';
import 'package:cleer_core/models/status_history/status_history.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer_core/utils/riverpod_extensions.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'agreement_provider.g.dart';

@Riverpod(keepAlive: true, retry: noRetry)
class UserOngoingAgreements extends _$UserOngoingAgreements {
  StreamSubscription? _updateSub;
  LiveRefreshController? _liveRefresh;

  final _log = AmplifyLogger('UserOngoingAgreements');

  @override
  FutureOr<List<Agreement>> build() async {
    if (ref.watch(guestModeProvider)) return _sort(List.of(SampleData.ongoingAgreements));
    final repository = ref.watch(agreementRepositoryProvider);

    // The "Self-Healing" Listener MUST be at the top
    ref.listenForSubscriptionRecovery(
      onSyncRequired: () {
        // We rely on Riverpod's reactivity to the UserProfile recovery.
        // No manual sync needed here to avoid race conditions.
      },
      onReconnectRequired: () {
        _log.info('📡 Agreements Recovery: Restarting Stream');
        _setupSubscription();
      },
    );

    final userId = await ref.watch(userProfileProvider.selectAsync((user) => user?.id));
    if (userId == null) return [];

    // Initial setup
    _setupSubscription();

    ref.onDispose(() => _updateSub?.cancel());

    final result = await repository.getUserOngoingAgreements();
    if (ref.mounted) _liveRefresh = attachLiveRefresh(ref, () async {
      final value = (await repository.getUserOngoingAgreements()).getOrThrow();
      if (ref.mounted) state = AsyncData(_sort(value));
    }, onError: (e, st) {
      // A failed background re-read keeps the last good list on screen; the next re-read tries again.
      if (ref.mounted && !state.hasValue) state = AsyncError(e, st);
    });
    return _sort(result.getOrThrow());
  }

  void _setupSubscription() {
    _updateSub?.cancel();
    _updateSub = ref
        .read(agreementRepositoryProvider)
        .observeUserAgreementsUpdates()
        .listen(
          _handleUpdate,
          onError: (e) => _log.error('❌ Agreements Subscription Error', e),
        );
  }

  Future<void> _handleUpdate(Agreement item) async { _liveRefresh?.notify(); }

  // Helpers to keep build() clean
  List<Agreement> _sort(List<Agreement> list) =>
      [...list]..sort((a, b) => (b.createdAt ?? DateTime(1970)).compareTo(a.createdAt ?? DateTime(1970)));
}

@Riverpod(keepAlive: true, retry: noRetry)
class UserCompletedAgreements extends _$UserCompletedAgreements {
  StreamSubscription? _updateSub;
  LiveRefreshController? _liveRefresh;
  final _log = AmplifyLogger('UserCompletedAgreements');

  @override
  FutureOr<PaginatedList<Agreement>> build() async {
    if (ref.watch(guestModeProvider)) return PaginatedList(items: SampleData.completedAgreements, hasNextPage: false);
    final repository = ref.watch(agreementRepositoryProvider);

    ref.listenForSubscriptionRecovery(
      onSyncRequired: () {
        // We rely on Riverpod's reactivity to the UserProfile recovery.
      },
      onReconnectRequired: () {
        _log.info('📡 Completed Agreements Recovery: Restarting Stream');
        _setupSubscription();
      },
    );

    final userId = await ref.watch(userProfileProvider.selectAsync((user) => user?.id));
    if (userId == null) return const PaginatedList(items: [], hasNextPage: false);

    _setupSubscription();

    ref.onDispose(() => _updateSub?.cancel());

    final result = await repository.getUserCompletedAgreements();
    if (ref.mounted) _liveRefresh = attachLiveRefresh(ref, () async {
      final fresh = (await repository.getUserCompletedAgreements()).getOrThrow();
      if (!ref.mounted) return;
      final current = state.value;
      final byId = {for (final a in [...?current?.items, ...fresh.items]) a.id: a};
      state = AsyncData(fresh.copyWith(items: byId.values.toList(),
        hasNextPage: current?.hasNextPage == true || fresh.hasNextPage,
        nextRequest: current?.nextRequest ?? fresh.nextRequest));
    }, onError: (e, st) { if (ref.mounted && !state.hasValue) state = AsyncError(e, st); });
    return result.getOrThrow();
  }

  void _setupSubscription() {
    _updateSub?.cancel();
    _updateSub = ref
        .read(agreementRepositoryProvider)
        .observeUserAgreementsUpdates()
        .listen(
          _handleUpdate,
          onError: (e) => _log.error('❌ Agreements Subscription Error', e),
        );
  }

  Future<void> _handleUpdate(Agreement item) async { _liveRefresh?.notify(); }

  bool _loadingMore = false;
  Future<void> loadMore() async {
    final currentList = state.value;
    if (_loadingMore || currentList == null || !currentList.hasNextPage || currentList.nextRequest == null) return;
    _loadingMore = true;
    try {
      final result = await ref.read(agreementRepositoryProvider).getUserCompletedAgreements(nextRequest: currentList.nextRequest);
      if (!ref.mounted) return;
      final nextPage = result.getOrThrow();
      final latest = state.value ?? currentList;
      final byId = {for (final item in [...latest.items, ...nextPage.items]) item.id: item};
      state = AsyncData(latest.copyWith(items: byId.values.toList(), hasNextPage: nextPage.hasNextPage, nextRequest: nextPage.nextRequest));
    } finally { _loadingMore = false; }
  }

}

@Riverpod(retry: noRetry)
class AgreementStatusHistory extends _$AgreementStatusHistory {
  StreamSubscription? _createSub;
  final _log = AmplifyLogger('AgreementStatusHistory');

  @override
  FutureOr<List<StatusHistory>> build(String agreementId) async {
    if (ref.watch(guestModeProvider)) return _sort(SampleData.statusHistory(agreementId));
    // Keep in memory for 5 mins of inactivity
    ref.cacheFor(const Duration(minutes: 5));

    ref.listenForSubscriptionRecovery(
      onSyncRequired: () async {
        final result = await ref
            .read(agreementRepositoryProvider)
            .getAgreementStatusHistory(agreementId);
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

    ref.onDispose(() => _createSub?.cancel());

    final result = await ref
        .read(agreementRepositoryProvider)
        .getAgreementStatusHistory(agreementId);
    // The timeline was only ever added to by live events. A missed event left it on an old stage until the deal was
    // reopened, so it now re-reads like the deal itself: on a change to this deal, and once a minute as a safety net.
    if (ref.mounted) {
      attachLiveRefresh(ref, () async {
        final fresh = await ref.read(agreementRepositoryProvider).getAgreementStatusHistory(agreementId);
        if (ref.mounted) fresh.fold((list) => state = AsyncData(_sort(list)), (_) {});
      }, agreementId: agreementId);
    }
    return _sort(result.getOrThrow());
  }

  void _setupSubscription(String agreementId) {
    _createSub?.cancel();
    _createSub = ref
        .read(agreementRepositoryProvider)
        .observeAgreementStatusHistoryCreates(agreementId)
        .listen(
          (newItem) {
            final current = state.value ?? [];
            // A re-read may already hold this step: never show it twice.
            if (current.contains(newItem)) return;
            state = AsyncData(_sort([...current, newItem]));
          },
          onError: (e) =>
              _log.error('❌ Agreement History Subscription Error', e),
        );
  }

  List<StatusHistory> _sort(List<StatusHistory> list) =>
      [...list]..sort((a, b) => (b.createdAt ?? DateTime(1970)).compareTo(a.createdAt ?? DateTime(1970)));
}

@Riverpod(retry: noRetry)
class AgreementDetails extends _$AgreementDetails {
  StreamSubscription? _updateSub;
  LiveRefreshController? _liveRefresh;
  final _log = AmplifyLogger('AgreementDetails');

  @override
  FutureOr<Agreement> build(String agreementId) async {
    if (ref.watch(guestModeProvider)) {
      return [...SampleData.ongoingAgreements, ...SampleData.completedAgreements].firstWhere((a) => a.id == agreementId);
    }
    final repository = ref.watch(agreementRepositoryProvider);

    ref.listenForSubscriptionRecovery(
      onSyncRequired: () async {
        final result = await repository.getAgreement(agreementId);
        result.fold(
          (item) => state = AsyncData(item),
          (failure) => state = AsyncError(failure, StackTrace.current),
        );
      },
      onReconnectRequired: () => _setupSubscription(agreementId),
    );

    _setupSubscription(agreementId);

    ref.onDispose(() => _updateSub?.cancel());

    final result = await repository.getAgreement(agreementId);
    if (ref.mounted) _liveRefresh = attachLiveRefresh(ref, () async {
      final value = (await repository.getAgreement(agreementId)).getOrThrow();
      if (ref.mounted) state = AsyncData(value);
    }, agreementId: agreementId, onError: (e, st) { if (ref.mounted && !state.hasValue) state = AsyncError(e, st); });
    return result.getOrThrow();
  }

  void _setupSubscription(String agreementId) {
    _updateSub?.cancel();
    _updateSub = ref
        .read(agreementRepositoryProvider)
        .observeUserAgreementsUpdates()
        .where((a) => a.id == agreementId)
        .listen(
          (_) => _liveRefresh?.notify(),
          onError: (e) =>
              _log.error('❌ Agreement Details Subscription Error', e),
        );
  }
}

@riverpod
List<Agreement> needsActionAgreements(Ref ref) {
  final agreements = ref.watch(userOngoingAgreementsProvider).value ?? [];
  final currentUser = ref.watch(userProfileProvider).value;

  return agreements.where((agreement) {
    final isSender = (agreement.senderId ?? agreement.sender?.id) == currentUser?.id;
    final isRecipient = (agreement.recipientId ?? agreement.recipient?.id) == currentUser?.id;

    // 1. Core agreement states
    bool needsAction =
        pendingAgreementNeedsAction(agreement, currentUser?.id) ||
        (agreement.status == AgreementStatus.readyForRelease && isSender);

    // 2. Nested states once the money is held
    final sellerActs = paidAgreementSellerActs(agreement);
    if (sellerActs != null && (sellerActs ? isRecipient : isSender)) {
      needsAction = true;
    }

    return needsAction;
  }).toList();
}

@riverpod
List<Agreement> awaitingOtherPartyAgreements(Ref ref) {
  final agreements = ref.watch(userOngoingAgreementsProvider).value ?? [];
  final currentUser = ref.watch(userProfileProvider).value;

  return agreements.where((agreement) {
    final isSender = (agreement.senderId ?? agreement.sender?.id) == currentUser?.id;
    final isRecipient = (agreement.recipientId ?? agreement.recipient?.id) == currentUser?.id;

    // 1. Core agreement states
    bool isAwaiting =
        pendingAgreementAwaitsOtherParty(agreement, currentUser?.id) ||
        (agreement.status == AgreementStatus.readyForRelease && isRecipient);

    // 2. Nested states once the money is held
    final sellerActs = paidAgreementSellerActs(agreement);
    if (sellerActs != null && (sellerActs ? isSender : isRecipient)) {
      isAwaiting = true;
    }

    return isAwaiting;
  }).toList();
}

@riverpod
Future<double> currentlyProtectedAmount(Ref ref) async {
  final agreements = await ref.watch(userOngoingAgreementsProvider.future);
  // Awaiting acceptance/payment is not evidence that money is held.
  final funded = agreements.where((agreement) => const [
    AgreementStatus.funded, AgreementStatus.inProgress, AgreementStatus.readyForRelease,
    AgreementStatus.processingRelease, AgreementStatus.disputed,
  ].contains(agreement.status)).toList();
  final amounts = await Future.wait(funded.map((agreement) async {
    if (agreement.disbursementType != DisbursementType.milestones) return agreement.amount;
    final milestones = await ref.watch(agreementMilestonesProvider(agreement.id!).future);
    return milestones.where((m) => m.status != .released)
        .fold<double>(0, (total, milestone) => total + milestone.amount);
  }));
  return amounts.fold<double>(0, (total, amount) => total + amount);
}

/// Home's money and stage figures: what the user paid that is still held, what is held for them as a seller,
/// and their open deals by stage. A staged deal counts only the stages not yet released.
@riverpod
Future<HomeDealSummary> homeDealSummary(Ref ref) async {
  final agreements = await ref.watch(userOngoingAgreementsProvider.future);
  // Wait for the profile: without the user's id every held deal would count as paid by them until it arrived.
  String? userId;
  try {
    userId = await ref.watch(userProfileProvider.selectAsync((user) => user?.id));
  } catch (_) {
    userId = null;
  }
  final staged = agreements
      .where((agreement) =>
          agreement.id != null &&
          agreementHoldsMoney(agreement.status) &&
          agreement.disbursementType == DisbursementType.milestones)
      .toList();
  final unreleased = await Future.wait(staged.map((agreement) async {
    final milestones = await ref.watch(agreementMilestonesProvider(agreement.id!).future);
    return milestones.where((m) => m.status != .released)
        .fold<double>(0, (total, milestone) => total + milestone.amount);
  }));
  final heldById = <String, double>{for (final (i, agreement) in staged.indexed) agreement.id!: unreleased[i]};
  return summariseHomeDeals(agreements, userId, heldAmount: (agreement) => heldById[agreement.id] ?? agreement.amount);
}

@riverpod
Future<(int count, double sent, double received)> userPerformanceStats(
  Ref ref,
) async {
  final userId = await ref.watch(userProfileProvider.selectAsync((user) => user?.id));
  if (userId == null) return (0, 0.0, 0.0);

  // TODO(aggregation): This currently calculates stats based on the local paginated list
  // to avoid a "Sync Storm" of network calls. For large datasets, these aggregates
  // should be moved to a specific backend endpoint or computed via a Lambda function.
  final completedAgreements = await ref.watch(
    userCompletedAgreementsProvider.future,
  );

  int successfulCount = 0;
  double totalSent = 0.0;
  double totalReceived = 0.0;

  for (final agreement in completedAgreements.items) {
    if (agreement.status == AgreementStatus.released) {
      successfulCount++;
      if ((agreement.senderId ?? agreement.sender?.id) == userId) {
        totalSent += agreement.amount;
      }
      if ((agreement.recipientId ?? agreement.recipient?.id) == userId) {
        totalReceived += agreement.amount;
      }
    }
  }

  return (successfulCount, totalSent, totalReceived);
}
