import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/home/activity_timeline/widgets/activity_details_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'screenshots/harness.dart';

/// Alerts-Map: each alert opens the page where you can act on it.
void main() {
  testWidgets('"New sign-in on another phone" opens the signed-in devices page', (tester) async {
    await pumpScreen(
      tester,
      const ActivityDetailsScreen(id: 'signin-1'),
      overrides: [
        activityDetailsProvider('signin-1').overrideWith((ref) async => {
              'activity': {
                'heading': 'New sign-in on another phone',
                'supportingText': 'Someone signed in to your Cleer account on a new phone (Tecno Spark).',
                'createdAt': '2026-12-10T01:14:00Z',
              },
              'agreementId': null,
              'accountDevices': true,
            }),
      ],
      extraRoutes: [GoRoute(path: '/profile/devices', builder: (_, _) => const Text('devices page'))],
    );
    expect(find.text('New sign-in on another phone'), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-account-lock')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('activity-account-devices')));
    await settle(tester);
    expect(find.text('devices page'), findsOneWidget);
    expect(tr.activityOpenDevices, 'See your devices');
  });
}
