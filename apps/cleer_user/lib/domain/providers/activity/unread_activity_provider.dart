import 'package:cleer/domain/providers/activity/activity_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'unread_activity_provider.g.dart';

/// Gap 02 — drives the bell badge. Activity.isRead already exists on the model.
@riverpod
int unreadActivityCount(Ref ref) {
  final items = ref.watch(userActivitiesProvider).value?.items ?? const [];
  return items.where((a) => a.isRead != true).length;
}
