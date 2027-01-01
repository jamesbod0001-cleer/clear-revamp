import 'package:cleer/domain/providers/activity/activity_provider.dart';
import 'package:cleer/domain/providers/activity/unread_activity_provider.dart';
import 'package:cleer_core/models/activity/activity.dart';
import 'package:cleer_core/models/activity/activity_enums.dart';
import 'package:cleer_core/models/paginated_list/paginated_list.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

int _reads = 0;

class _Feed extends UserActivities {
  @override
  Future<PaginatedList<Activity>> build() async {
    _reads++;
    return PaginatedList(
      items: [
        for (final (id, read) in [('a1', false), ('a2', true), ('a3', false)])
          Activity(id: id, userId: 'u1', type: ActivityType.payment, heading: 'h', supportingText: 's', isRead: read),
      ],
      hasNextPage: true,
      nextRequest: 'page-2',
    );
  }
}

void main() {
  setUp(() => _reads = 0);

  test('Marking Activity read updates the loaded rows without reading the feed again', () async {
    final container = ProviderContainer(overrides: [userActivitiesProvider.overrideWith(_Feed.new)]);
    addTearDown(container.dispose);
    await container.read(userActivitiesProvider.future);
    expect(container.read(unreadActivityCountProvider), 2);

    container.read(userActivitiesProvider.notifier).markAllReadLocally();

    final feed = container.read(userActivitiesProvider).value!;
    expect(feed.items.every((a) => a.isRead), isTrue);
    expect(container.read(unreadActivityCountProvider), 0);
    // The next page is kept, and page one was read only once.
    expect(feed.nextRequest, 'page-2');
    expect(_reads, 1);
  });

  test('Marked read before the first read finishes: the feed is read again, so nothing shows unread', () async {
    final container = ProviderContainer(overrides: [userActivitiesProvider.overrideWith(_Feed.new)]);
    addTearDown(container.dispose);
    final sub = container.listen(userActivitiesProvider, (_, _) {});
    addTearDown(sub.close);
    container.read(userActivitiesProvider.notifier).markAllReadLocally();
    await container.read(userActivitiesProvider.future);
    expect(_reads, 2);
  });
}
