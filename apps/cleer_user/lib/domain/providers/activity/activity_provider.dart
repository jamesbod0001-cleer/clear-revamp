import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'dart:async';

import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/utils/riverpod_extensions.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/activity/activity.dart';
import 'package:cleer_core/models/paginated_list/paginated_list.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'activity_provider.g.dart';

@Riverpod(keepAlive: true, retry: noRetry)
class UserActivities extends _$UserActivities {
  StreamSubscription? _createSub;
  final _log = AmplifyLogger('UserActivities');

  @override
  FutureOr<PaginatedList<Activity>> build() async {
    if (ref.watch(guestModeProvider)) return PaginatedList(items: SampleData.activities, hasNextPage: false);
    final repository = ref.watch(activityRepositoryProvider);

    // The "Self-Healing" Listener for Offline/Online Recovery
    ref.listenForSubscriptionRecovery(
      onSyncRequired: () {
        // We rely on Riverpod's reactivity to the UserProfile recovery.
      },
      onReconnectRequired: () {
        final userId = ref.read(userProfileProvider).value?.id;
        if (userId == null) return;
        _log.info('📡 Activities Recovery: Restarting Stream');
        _setupSubscription(userId);
      },
    );

    final userId = await ref.watch(userProfileProvider.selectAsync((user) => user?.id));
    if (userId == null) {
      return PaginatedList(items: [], hasNextPage: false);
    }

    // Initial setup for Real-time Creation
    _setupSubscription(userId);

    ref.onDispose(() => _createSub?.cancel());

    // Initial Fetch (Page 1)
    final result = await repository.getUserActivities(userId: userId);
    if (ref.mounted) attachLiveRefresh(ref, () async {
      final fresh = (await repository.getUserActivities(userId: userId)).getOrThrow();
      if (!ref.mounted) return;
      final current = state.value;
      final rows = {for (final a in [...?current?.items, ...fresh.items]) a.id: a}.values.toList()
        ..sort((a, b) => (b.createdAt ?? DateTime(1970)).compareTo(a.createdAt ?? DateTime(1970)));
      state = AsyncData(fresh.copyWith(items: rows, hasNextPage: current?.hasNextPage == true || fresh.hasNextPage, nextRequest: current?.nextRequest ?? fresh.nextRequest));
    }, onError: (e, st) { if (ref.mounted && !state.hasValue) state = AsyncError(e, st); });
    return result.getOrThrow();
  }

  void _setupSubscription(String userId) {
    _createSub?.cancel();
    _createSub = ref
        .read(activityRepositoryProvider)
        .observeUserActivityCreates(userId: userId)
        .listen(
          _handleNewActivity,
          onError: (e) => _log.error('❌ Activity Subscription Error', e),
        );
  }

  void _handleNewActivity(Activity newActivity) {
    final currentList = state.value;
    if (currentList == null) return;

    // Guard: Prevent duplicates if a network fetch and stream event arrive at the exact same time
    final exists = currentList.items.any((a) => a.id == newActivity.id);
    if (exists) return;

    // Prepend the new activity to the top of the list
    final newItems = [newActivity, ...currentList.items];

    // Ensure strict chronological sorting (Newest first)
    newItems.sort((a, b) => b.createdAt!.compareTo(a.createdAt!));

    // Update state while preserving pagination tokens
    state = AsyncData(
      currentList.copyWith(items: newItems),
    );
  }

  /// After the server has marked every activity read: mark the loaded ones read here too, instead of reading the
  /// feed again. Re-reading dropped the pages already loaded, restarted the live subscription, and fetched page one a
  /// second time each time Activity opened.
  void markAllReadLocally() {
    final current = state.value;
    // Still on its first read, which may have started before the server marked them: read again, as before.
    if (current == null) return ref.invalidateSelf();
    if (current.items.every((a) => a.isRead)) return;
    state = AsyncData(current.copyWith(items: [for (final a in current.items) a.isRead ? a : a.copyWith(isRead: true)]));
  }

  /// Called by the UI when the user scrolls to the bottom of the feed
  /// False only when the next page could not be read, so the screen can say so and offer a retry.
  bool _loadingMore = false;
  Future<bool> loadMore() async {
    if (_loadingMore) return true;
    final currentList = state.value;

    // Guard: If we are already loading, or there's no next page, do nothing
    if (currentList == null || !currentList.hasNextPage || currentList.nextRequest == null) {
      return true;
    }

    final user = await ref.read(userProfileProvider.future);
    if (user == null) return true;

    final repository = ref.read(activityRepositoryProvider);

    _loadingMore = true;
    final result = await repository.getUserActivities(
      userId: user.id,
      nextRequest: currentList.nextRequest, // Pass the token to Amplify
    );

    _loadingMore = false;
    if (!ref.mounted) return true;
    if (!result.isSuccess()) return false;
    final nextPage = result.getOrThrow();

    // Append the new page to the bottom of the existing items
    state = AsyncData(
      PaginatedList(
        items: {for (final a in [...?state.value?.items, ...nextPage.items]) a.id: a}.values.toList(),
        hasNextPage: nextPage.hasNextPage,
        nextRequest: nextPage.nextRequest,
      ),
    );
    return true;
  }
}