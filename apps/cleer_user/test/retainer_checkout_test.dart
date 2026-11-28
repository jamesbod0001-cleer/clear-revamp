import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:flutter/material.dart';
import 'package:cleer/ui/payment_links/checkout/payment_link_checkout_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _Profile extends UserProfile {
  @override
  User build() => SampleData.guestUser;
}

class _SignedOutProfile extends UserProfile {
  @override
  User? build() => null;
}

class _Retainer extends Fake implements GrowthRepository {
  bool reminderEnabled = false;

  @override
  Future<ResultDart<Object, DataFailure>> action(
    String action, [
    Map<String, dynamic> payload = const {},
  ]) async {
    expect(payload['linkId'], 'retainer');
    if (action == 'startRetainerReminder') reminderEnabled = true;
    if (action == 'stopRetainerReminder') reminderEnabled = false;
    return Success({'enabled': reminderEnabled});
  }

  @override
  Future<ResultDart<Object, DataFailure>> publicLookup(
    String kind,
    Map<String, dynamic> params,
  ) async => const Success({
    'id': 'retainer',
    'title': 'Design support',
    'handle': 'ada',
    'slug': 'design-monthly',
    'amount': 4200,
    'monthlyRetainer': true,
    'retainerMonth': '2026-11',
  });
}

void main() {
  testWidgets('monthly reminders can be enabled and stopped from checkout', (
    tester,
  ) async {
    final repo = _Retainer();
    await pumpScreen(
      tester,
      const PaymentLinkCheckoutScreen(handle: 'ada', slug: 'design-monthly'),
      overrides: [
        growthRepositoryProvider.overrideWithValue(repo),
        userProfileProvider.overrideWith(_Profile.new),
      ],
    );
    final tile = find.byType(SwitchListTile);
    await tester.scrollUntilVisible(tile, 120);
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    await tester.tap(find.text('Remind me each month'));
    await tester.pumpAndSettle();
    expect(repo.reminderEnabled, isTrue);
    await tester.tap(find.text('Remind me each month'));
    await tester.pumpAndSettle();
    expect(repo.reminderEnabled, isFalse);
  });

  testWidgets(
    'monthly checkout shows the service month and future payment choice',
    (tester) async {
      await pumpScreen(
        tester,
        const PaymentLinkCheckoutScreen(handle: 'ada', slug: 'design-monthly'),
        overrides: [
          growthRepositoryProvider.overrideWithValue(_Retainer()),
          userProfileProvider.overrideWith(_SignedOutProfile.new),
        ],
      );
      expect(find.text('Service for November 2026'), findsOneWidget);
      expect(
        find.textContaining('Return to this link if you want to pay'),
        findsOneWidget,
      );
      expect(find.text("Open this month's payment"), findsOneWidget);
      expect(find.textContaining('seller ships'), findsNothing);
    },
  );
}
