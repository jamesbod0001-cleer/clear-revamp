import 'package:cleer/routing/routes.dart';
import 'package:cleer/routing/safe_path.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/home/activity_timeline/widgets/activity_details_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'screenshots/harness.dart';

/// Alerts-Map: the alerts added for the designed messages (amplify/functions/shared/deal-nudges.ts and the payout
/// notice) are all about one deal. The server sends `/agreements/details/{deal}` as the push route
/// (activityPushRoute), and in the app the alert opens that deal. These are their headings.
const newAlerts = [
  'The buyer hasn’t confirmed yet',
  'A buyer is waiting for you',
  'A stage is due tomorrow',
  'Cleer is checking this payment',
  'Payment check done',
  'Payment going back to the sender',
  'Payout sent',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the push route of every new alert is a path the app opens: the deal page', () {
    final router = GoRouter(routes: $appRoutes);
    addTearDown(router.dispose);
    const route = '/agreements/details/goods12345';
    expect(safeInternalPath(route), route);
    final match = router.configuration.findMatch(Uri.parse(route));
    expect(match.isError, isFalse);
    expect(match.matches, isNotEmpty);
    expect(match.pathParameters['id'], 'goods12345');
    expect(match.fullPath, '/agreements/details/:id');
  });

  for (final heading in newAlerts) {
    testWidgets('"$heading" opens the deal from its alert', (tester) async {
      await pumpScreen(
        tester,
        const ActivityDetailsScreen(id: 'alert-1'),
        overrides: [
          activityDetailsProvider('alert-1').overrideWith((ref) async => {
                'activity': {
                  'heading': heading,
                  'supportingText': 'Details of the alert.',
                  'formattedAmount': '₦22,500.00',
                  'createdAt': '2026-12-20T09:00:00Z',
                },
                'agreementId': 'goods12345',
                'deal': {'shortCode': 'AAAA-BBBB', 'title': 'Sofa set', 'amount': 22500, 'counterparty': 'Ngozi O.'},
              }),
        ],
        extraRoutes: [GoRoute(path: '/agreements/details/:id', builder: (_, s) => Text('deal ${s.pathParameters['id']}'))],
      );
      expect(find.text(heading), findsOneWidget);
      await tester.ensureVisible(find.text(tr.openTheDeal));
      await tester.tap(find.text(tr.openTheDeal));
      await settle(tester);
      expect(find.text('deal goods12345'), findsOneWidget);
    });
  }

  test('the deal route used by the alert is the one the app builds', () {
    expect(AgreementDetailsRoute(id: 'goods12345').location, '/agreements/details/goods12345');
  });
}
