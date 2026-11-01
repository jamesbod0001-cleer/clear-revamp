import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'dart:async';

import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/providers/milestone/milestone_provider.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer/utils/riverpod_extensions.dart';
import 'package:cleer_core/models/agreement/agreement.dart';
import 'package:cleer_core/models/agreement/agreement_enums.dart';
import 'package:cleer_core/models/physical_delivery_context/physical_delivery_context_enums.dart';
import 'package:cleer_core/models/paginated_list/paginated_list.dart';
import 'package:cleer_core/models/status_history/status_history.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer_core/utils/riverpod_extensions.dart';
import 'package:collection/collection.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'agreement_provider.g.dart';

@Riverpod(keepAlive: true, retry: noRetry)
class UserOngoingAgreements extends _$UserOngoingAgreements {
  StreamSubscription? _updateSub;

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

    final user = await ref.watch(userProfileProvider.future);
    if (user == null) return [];

    // Initial setup
    _setupSubscription();

    ref.onDispose(() => _updateSub?.cancel());

    final result = await repository.getUserOngoingAgreements();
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

  Future<void> _handleUpdate(Agreement incompleteItem) async {
    final repository = ref.read(agreementRepositoryProvider);
    final agreementResult = await repository.getAgreement(incompleteItem.id!);
    if (!ref.mounted) return;

    if (agreementResult.isError()) return;
    final updatedItem = agreementResult.getOrNull()!;

    final currentList = state.value ?? [];
    final oldItem = currentList.singleWhereOrNull(
      (i) => i.id == updatedItem.id,
    );

    final isOngoing = _isOngoing(updatedItem.status);
    final isTerminal = _isTerminal(updatedItem.status);

    List<Agreement> newList;

    if (oldItem == null) {
      if (!isOngoing) return;
      newList = [updatedItem, ...currentList];
    } else {
      if (isOngoing) {
        newList = currentList
            .map((i) => i.id == updatedItem.id ? updatedItem : i)
            .toList();
      } else if (isTerminal) {
        newList = currentList.where((i) => i.id != updatedItem.id).toList();
      } else {
        newList = currentList;
      }
    }
    state = AsyncData(_sort(newList));
  }

  // Helpers to keep build() clean
  List<Agreement> _sort(List<Agreement> list) =>
      list..sort((a, b) => b.createdAt!.compareTo(a.createdAt!));

  bool _isOngoing(AgreementStatus? s) => const [
    AgreementStatus.awaitingFunding,
    AgreementStatus.awaitingRecipient,
    AgreementStatus.funded,
    AgreementStatus.inProgress,
    AgreementStatus.readyForRelease,
    AgreementStatus.processingRelease,
    AgreementStatus.disputed,
  ].contains(s);

  bool _isTerminal(AgreementStatus? s) => const [
    AgreementStatus.released,
    AgreementStatus.rejected,
    AgreementStatus.cancelled,
  ].contains(s);
}

@Riverpod(keepAlive: true, retry: noRetry)
class UserCompletedAgreements extends _$UserCompletedAgreements {
  StreamSubscription? _updateSub;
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

    final user = await ref.watch(userProfileProvider.future);
    if (user == null) return const PaginatedList(items: [], hasNextPage: false);

    _setupSubscription();

    ref.onDispose(() => _updateSub?.cancel());

    final result = await repository.getUserCompletedAgreements();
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

  Future<void> _handleUpdate(Agreement incompleteItem) async {
    final repository = ref.read(agreementRepositoryProvider);
    final agreementResult = await repository.getAgreement(incompleteItem.id!);
    if (!ref.mounted) return;

    if (agreementResult.isError()) return;
    final updatedItem = agreementResult.getOrNull()!;

    final currentList = state.value;
    if (currentList == null) return;

    final isReleased = [AgreementStatus.released, AgreementStatus.cancelled, AgreementStatus.rejected].contains(updatedItem.status);

    if (!isReleased) {
      // Remove agreements that return to an open state.
      final exists = currentList.items.any((i) => i.id == updatedItem.id);
      if (exists) {
        final newItems = currentList.items
            .where((i) => i.id != updatedItem.id)
            .toList();
        state = AsyncData(currentList.copyWith(items: newItems));
      }
      return;
    }

    final exists = currentList.items.any((i) => i.id == updatedItem.id);
    List<Agreement> newItems;
    if (exists) {
      newItems = currentList.items
          .map((i) => i.id == updatedItem.id ? updatedItem : i)
          .toList();
    } else {
      newItems = [updatedItem, ...currentList.items];
    }

    // Sort: Newest first
    newItems.sort((a, b) => b.createdAt!.compareTo(a.createdAt!));

    state = AsyncData(currentList.copyWith(items: newItems));
  }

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
            state = AsyncData(_sort([...current, newItem]));
          },
          onError: (e) =>
              _log.error('❌ Agreement History Subscription Error', e),
        );
  }

  List<StatusHistory> _sort(List<StatusHistory> list) =>
      list..sort((a, b) => b.createdAt!.compareTo(a.createdAt!));
}

@Riverpod(retry: noRetry)
class AgreementDetails extends _$AgreementDetails {
  StreamSubscription? _updateSub;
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
    return result.getOrThrow();
  }

  void _setupSubscription(String agreementId) {
    _updateSub?.cancel();
    _updateSub = ref
        .read(agreementRepositoryProvider)
        .observeUserAgreementsUpdates()
        .where((a) => a.id == agreementId)
        .listen(
          (_) async {
            // When an update is detected, re-fetch to get the full object
            final result = await ref
                .read(agreementRepositoryProvider)
                .getAgreement(agreementId);
            if (!ref.mounted) return;
            if (result.isSuccess()) {
              state = AsyncData(result.getOrThrow());
            }
          },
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
    final isPending =
        agreement.status == AgreementStatus.awaitingRecipient ||
        agreement.status == AgreementStatus.awaitingFunding;
    final amINotInitiator = agreement.initiator?.id != currentUser?.id;
    final isSender = agreement.sender?.id == currentUser?.id;
    final isRecipient = agreement.recipient?.id == currentUser?.id;

    // 1. Core agreement states
    bool needsAction =
        (isPending && amINotInitiator) ||
        (agreement.status == AgreementStatus.readyForRelease && isSender);

    // 2. Nested states when the agreement is IN_PROGRESS
    if (agreement.status == AgreementStatus.inProgress) {
      // --- Physical Goods ---
      if (agreement.category == AgreementCategory.physicalGoods &&
          agreement.physicalDeliveryContext != null) {
        final deliveryStatus = agreement.physicalDeliveryContext!.status;
        if (isRecipient &&
            (deliveryStatus ==
                    PhysicalDeliveryContextStatus.awaitingPackaging ||
                deliveryStatus ==
                    PhysicalDeliveryContextStatus.awaitingDispatch)) {
          needsAction = true;
        } else if (isSender &&
            deliveryStatus ==
                PhysicalDeliveryContextStatus.awaitingBuyerAcknowledgement) {
          needsAction = true;
        }
      }
      // --- Services & Works (One-Time & Milestones) ---
      else if (agreement.category == AgreementCategory.servicesWork) {
        if (agreement.disbursementType == DisbursementType.oneTime) {
          // One-Time: Vendor needs to do the work and mark it complete
          if (isRecipient) needsAction = true;
        } else if (agreement.disbursementType == DisbursementType.milestones) {
          // Milestones: Cleanly check our denormalized NoSQL field!
          final activeStatus = agreement.activeMilestoneStatus;
          if (isRecipient && activeStatus == 'IN_PROGRESS') {
            needsAction = true; // Vendor needs to submit active milestone
          } else if (isSender && activeStatus == 'READY_FOR_RELEASE') {
            needsAction =
                true; // Client needs to approve active milestone payment
          }
        }
      }
    }

    return needsAction;
  }).toList();
}

@riverpod
List<Agreement> awaitingOtherPartyAgreements(Ref ref) {
  final agreements = ref.watch(userOngoingAgreementsProvider).value ?? [];
  final currentUser = ref.watch(userProfileProvider).value;

  return agreements.where((agreement) {
    final isPending =
        agreement.status == AgreementStatus.awaitingRecipient ||
        agreement.status == AgreementStatus.awaitingFunding;
    final amIInitiator = agreement.initiator?.id == currentUser?.id;
    final isSender = agreement.sender?.id == currentUser?.id;
    final isRecipient = agreement.recipient?.id == currentUser?.id;

    // 1. Core agreement states
    bool isAwaiting =
        (isPending && amIInitiator) ||
        (agreement.status == AgreementStatus.readyForRelease && isRecipient);

    // 2. Nested states when the agreement is IN_PROGRESS
    if (agreement.status == AgreementStatus.inProgress) {
      // --- Physical Goods ---
      if (agreement.category == AgreementCategory.physicalGoods &&
          agreement.physicalDeliveryContext != null) {
        final deliveryStatus = agreement.physicalDeliveryContext!.status;
        if (isSender &&
            (deliveryStatus ==
                    PhysicalDeliveryContextStatus.awaitingPackaging ||
                deliveryStatus ==
                    PhysicalDeliveryContextStatus.awaitingDispatch)) {
          isAwaiting = true;
        } else if (isRecipient &&
            deliveryStatus ==
                PhysicalDeliveryContextStatus.awaitingBuyerAcknowledgement) {
          isAwaiting = true;
        }
      }
      // --- Services & Works (One-Time & Milestones) ---
      else if (agreement.category == AgreementCategory.servicesWork) {
        if (agreement.disbursementType == DisbursementType.oneTime) {
          // One-Time: Client is waiting for Vendor to finish work
          if (isSender) isAwaiting = true;
        } else if (agreement.disbursementType == DisbursementType.milestones) {
          // Milestones: Cleanly check our denormalized NoSQL field!
          final activeStatus = agreement.activeMilestoneStatus;
          if (isSender && activeStatus == 'IN_PROGRESS') {
            isAwaiting =
                true; // Client waiting for Vendor to finish active milestone
          } else if (isRecipient && activeStatus == 'READY_FOR_RELEASE') {
            isAwaiting = true; // Vendor waiting for Client to release funds
          }
        }
      }
    }

    return isAwaiting;
  }).toList();
}

@riverpod
Future<double> currentlyProtectedAmount(Ref ref) async {
  final agreements = await ref.watch(userOngoingAgreementsProvider.future);
  final currentUser = ref.watch(userProfileProvider).value;

  double totalProtected = 0.0;

  for (final agreement in agreements) {
    final isRecipient = agreement.recipient?.id == currentUser?.id;
    if (agreement.status == AgreementStatus.awaitingFunding ||
        (isRecipient && agreement.status == .awaitingRecipient)) {
      continue;
    }

    if (agreement.disbursementType == .milestones) {
      final milestones = await ref.watch(
        agreementMilestonesProvider(agreement.id!).future,
      );

      for (final milestone in milestones) {
        if (milestone.status != .released) {
          totalProtected += milestone.amount;
        }
      }
    } else {
      totalProtected += agreement.amount;
    }
  }

  return totalProtected;
}

@riverpod
Future<(int count, double sent, double received)> userPerformanceStats(
  Ref ref,
) async {
  final user = await ref.watch(userProfileProvider.future);
  if (user == null) return (0, 0.0, 0.0);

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
      if (agreement.sender?.id == user.id) {
        totalSent += agreement.amount;
      }
      if (agreement.recipient?.id == user.id) {
        totalReceived += agreement.amount;
      }
    }
  }

  return (successfulCount, totalSent, totalReceived);
}
