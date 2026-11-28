import 'package:cleer/ui/home/activity_timeline/widgets/activity_details_screen.dart';
import 'package:cleer/ui/home/activity_timeline/widgets/activity_timeline_screen.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

class NoPrivateCalls implements GrowthRepository {
  int calls = 0;
  @override
  dynamic noSuchMethod(Invocation i) {
    calls++;
    throw StateError('Preview must not call private APIs');
  }
}

void main() {
  testWidgets(
    'sample activity detail renders its data and related agreement without a private API',
    (tester) async {
      final repo = NoPrivateCalls();
      await pumpScreen(
        tester,
        const ActivityDetailsScreen(id: 'ac1'),
        overrides: [
          ...guestOverrides,
          growthRepositoryProvider.overrideWithValue(repo),
        ],
      );
      expect(find.text('Package dispatched'), findsOneWidget);
      expect(find.text('Chioma shared 3 package photos'), findsOneWidget);
      expect(find.text('iPhone 15 Pro Max'), findsOneWidget);
      expect(find.text('View agreement'), findsOneWidget);
      expect(repo.calls, 0);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('preview timeline never submits a mark-read mutation', (
    tester,
  ) async {
    final repo = NoPrivateCalls();
    await pumpScreen(
      tester,
      const ActivityTimelineScreen(),
      overrides: [
        ...guestOverrides,
        growthRepositoryProvider.overrideWithValue(repo),
      ],
    );
    expect(find.text('Package dispatched'), findsOneWidget);
    expect(repo.calls, 0);
    expect(tester.takeException(), isNull);
  });
}
