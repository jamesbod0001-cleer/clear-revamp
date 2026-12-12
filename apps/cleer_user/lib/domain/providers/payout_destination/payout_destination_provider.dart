import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'dart:async';

import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer/utils/riverpod_extensions.dart';
import 'package:cleer_core/models/payout_destination/payout_destination.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'payout_destination_provider.g.dart';

/// The account shop and payment-link orders are paid to: the newest one, as the backend picks it
/// (amplify/functions/shared/seller-checkout.ts). Not simply the first row the list query happened to return.
PayoutDestination? latestPayoutDestination(List<PayoutDestination> all) {
  if (all.isEmpty) return null;
  final epoch = DateTime.fromMillisecondsSinceEpoch(0);
  return all.reduce((a, b) => (b.createdAt ?? epoch).isAfter(a.createdAt ?? epoch) ? b : a);
}

/// [all] with [added] in it once: the same account arriving twice (from the save and from the live update) is one row.
List<PayoutDestination> withPayoutDestination(List<PayoutDestination> all, PayoutDestination added) =>
    all.any((d) => d.accountNumber == added.accountNumber && d.bankCode == added.bankCode) ? all : [...all, added];

/// Newest first. A bank shown the moment it is added may have no date from the server yet: it counts as newest,
/// and never crashes the list.
List<PayoutDestination> newestBankFirst(List<PayoutDestination> all) {
  final now = DateTime.now();
  return [...all]..sort((a, b) => (b.createdAt ?? now).compareTo(a.createdAt ?? now));
}

@Riverpod(keepAlive: true, retry: noRetry)
class UserPayoutDestinations extends _$UserPayoutDestinations {
  StreamSubscription? _createSub;
  StreamSubscription? _deleteSub;

  final _log = AmplifyLogger('UserPayoutDestinations');

  @override
  FutureOr<List<PayoutDestination>> build() async {
    final repository = ref.watch(payoutDestinationRepositoryProvider);
    // Kept for the whole session: also re-read when a change is pushed or the live connection comes back.
    rereadOnChange(ref);

    ref.listenForSubscriptionRecovery(
      onSyncRequired: () async {
        final userId = ref.read(userProfileProvider).value?.id;
        if (userId == null) return;

        _log.info('🔄 Payout Sync: Fetching latest destinations');
        final result = await repository.getPayoutDestinationsByUser(userId);
        result.fold(
          (list) => state = AsyncData(list),
          (failure) => state = AsyncError(failure, StackTrace.current),
        );
      },
      onReconnectRequired: () {
        final userId = ref.read(userProfileProvider).value?.id;
        if (userId == null) return;
        _setupSubscriptions(userId);
      },
    );

    final userId = await ref.watch(userProfileProvider.selectAsync((user) => user?.id));
    if (userId == null) {
      return [];
    }

    _setupSubscriptions(userId);

    ref.onDispose(() {
      _createSub?.cancel();
      _deleteSub?.cancel();
    });

    final result = await repository.getPayoutDestinationsByUser(userId);
    return result.getOrThrow();
  }

  /// Shows an account the server has just saved, without waiting for the live create event (which can be late or
  /// missed on a weak connection, leaving the list empty until the page is reloaded).
  void addLocal(PayoutDestination added) => state = AsyncData(withPayoutDestination(state.value ?? const [], added));

  /// Drops an account the server has just removed, without waiting for the live delete event.
  void removeLocal(PayoutDestination removed) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.where((d) => d.accountNumber != removed.accountNumber || d.bankCode != removed.bankCode).toList());
  }

  void _setupSubscriptions(String userId) {
    final repo = ref.read(payoutDestinationRepositoryProvider);

    _createSub?.cancel();
    _deleteSub?.cancel();

    _createSub = repo.observeUserPayoutDestinationsCreates(userId).listen((
      newItem,
    ) {
      state = AsyncData(withPayoutDestination(state.value ?? const [], newItem));
    }, onError: (e) => _log.error('❌ Payout Create Subscription Error', e));

    _deleteSub = repo.observeUserPayoutDestinationsDeletes(userId).listen((
      deletedItem,
    ) {
      final current = state.value ?? [];
      state = AsyncData(
        current
            .where((item) => item.accountNumber != deletedItem.accountNumber || item.bankCode != deletedItem.bankCode)
            .toList(),
      );
    }, onError: (e) => _log.error('❌ Payout Delete Subscription Error', e));
  }
}
