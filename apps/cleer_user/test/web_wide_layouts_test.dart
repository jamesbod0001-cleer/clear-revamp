import 'package:cleer/domain/policies/find_request.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/home/home/view_model/notification_permission_view_model.dart';
import 'package:cleer/ui/home/home/widgets/escrow_summary_card.dart';
import 'package:cleer/ui/home/home/widgets/home_screen.dart';
import 'package:cleer/ui/storefront/find/find_widgets.dart';
import 'package:cleer/ui/storefront/widgets/find_product_bar.dart';
import 'package:cleer/ui/storefront/widgets/nearby_storefronts_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

class _NoNudge extends NotificationPermissionViewModel {
  @override
  Future<bool> checkAndShowNudge() async => false;
}

class _SignedOut extends AuthUseCase {
  @override
  AuthState build() => const AuthState.signedOut();
}

/// Three exact matches (own rider, courier, pick-up) and one close match.
const _results = {
  'searchTerm': 'iphone 13',
  'radiusKm': null,
  'sellers': [
    {
      'handle': 'rider-shop',
      'name': 'Rider Shop',
      'product': 'iPhone 13',
      'listingId': 'l1',
      'completed': 14,
      'rating': 4.9,
      'distanceKm': 2,
      'price': 200000,
      'match': 'exact',
      'delivery': ['RIDER'],
      'ownDeliveryFee': 2000,
      'ownDeliveryDays': 0,
    },
    {
      'handle': 'courier-shop',
      'name': 'Courier Shop',
      'product': 'iPhone 13 128GB',
      'listingId': 'l2',
      'completed': 3,
      'distanceKm': 6,
      'price': 210000,
      'match': 'exact',
      'delivery': ['COURIER'],
      'courierReady': true,
    },
    {
      'handle': 'pickup-shop',
      'name': 'Pickup Shop',
      'product': 'iPhone 13 blue',
      'listingId': 'l3',
      'city': 'Ikeja',
      'price': 205000,
      'match': 'exact',
      'pickup': true,
    },
    {
      'handle': 'close-shop',
      'name': 'Close Shop',
      'product': 'iPhone 13 mini',
      'listingId': 'l4',
      'distanceKm': 9,
      'price': 180000,
      'match': 'close',
      'pickup': true,
    },
  ],
  'businesses': [],
  'externalStatus': 'ready',
};

class _Repository extends Fake implements GrowthRepository {
  @override
  Future<ResultDart<Object, DataFailure>> action(
    String action, [
    Map<String, dynamic> payload = const {},
  ]) async => action.startsWith('productRequest')
      ? const Success({'requests': <Object>[]})
      : const Success(_results);

  @override
  Future<ResultDart<Object, DataFailure>> publicLookup(
    String kind,
    Map<String, dynamic> params,
  ) async => const Success(_results);
}

Future<void> _pumpHome(WidgetTester tester, Size size) async {
  await pumpScreen(
    tester,
    const HomeScreen(),
    size: size,
    overrides: [
      ...guestOverrides,
      notificationPermissionViewModelProvider.overrideWith(_NoNudge.new),
    ],
  );
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> _find(WidgetTester tester, Size size) async {
  await pumpScreen(
    tester,
    const NearbyStorefrontsScreen(),
    size: size,
    overrides: [
      growthRepositoryProvider.overrideWithValue(_Repository()),
      authUseCaseProvider.overrideWith(_SignedOut.new),
    ],
  );
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).first, 'iPhone 13');
  await tester.tap(find.text('Search'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).last, 'Alaba Market');
  await tester.pumpAndSettle();
  await tester.tap(find.text('Use “Alaba Market”'));
  await tester.pumpAndSettle(const Duration(seconds: 2));
}

void main() {
  group('Web-Home', () {
    testWidgets('wide: two columns, "More" shown open', (tester) async {
      await _pumpHome(tester, const Size(1300, 1600));
      expect(find.byKey(const Key('home-wide')), findsOneWidget);
      final left = find.byKey(const Key('home-wide-left'));
      final right = find.byKey(const Key('home-wide-right'));
      expect(
        find.descendant(of: left, matching: find.byType(EscrowSummaryCard)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: right,
          matching: find.byKey(const Key('home-help')),
        ),
        findsOneWidget,
      );
      // "More" is not a toggle here: its tools show at once, in the right column.
      expect(find.byKey(const Key('home-more')), findsNothing);
      expect(
        find.descendant(of: right, matching: find.byType(FindProductBar)),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(right).dx,
        greaterThan(tester.getTopRight(left).dx),
      );
      // The balance card keeps its line about who holds the money.
      expect(
        find.text('Held safely until you approve · Payments by Flutterwave'),
        findsOneWidget,
      );
      await snap(tester, 'home_wide');
      expect(tester.takeException(), isNull);
    });

    testWidgets('narrow: one column, "More" closed until tapped', (
      tester,
    ) async {
      await _pumpHome(tester, const Size(390, 1900));
      expect(find.byKey(const Key('home-wide')), findsNothing);
      expect(find.byKey(const Key('home-more')), findsOneWidget);
      expect(find.byType(FindProductBar), findsNothing);
      await tester.tap(find.byKey(const Key('home-more')));
      await tester.pump();
      expect(find.byType(FindProductBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Web-Find', () {
    testWidgets(
      'wide: results as a table, with the match count and what "You pay" includes',
      (tester) async {
        await _find(tester, const Size(1300, 1400));
        expect(find.byKey(const ValueKey('find-match-count')), findsOneWidget);
        expect(find.text('3 exact matches, 1 close match'), findsOneWidget);
        expect(find.byKey(const ValueKey('find-table')), findsOneWidget);
        expect(find.byKey(const ValueKey('find-table-note')), findsOneWidget);
        expect(find.text('Totals include delivery and fee'), findsOneWidget);
        for (final h in ['Seller', 'Match', 'Delivery', 'You pay']) {
          expect(find.text(h), findsOneWidget, reason: h);
        }
        for (final s in [
          'Rider Shop',
          'Courier Shop',
          'Pickup Shop',
          'Close Shop',
        ]) {
          expect(find.text(s), findsOneWidget, reason: s);
        }
        // The figures are the cards': the rider's fee and the total from the same helpers; a courier is never priced.
        final sellers = [
          for (final s in _results['sellers']! as List)
            Map<String, dynamic>.from(s as Map),
        ];
        for (final s in sellers) {
          expect(
            find.text(findTotalLine(findCost(s)!)),
            findsOneWidget,
            reason: '${s['name']}',
          );
        }
        expect(find.text('₦2,000'), findsOneWidget);
        expect(find.text('Courier delivery'), findsOneWidget);
        expect(find.text('Close match'), findsOneWidget);
        expect(find.text('Buy safely with Cleer'), findsNWidgets(4));
        await snap(tester, 'find_wide');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('narrow: cards, with the same match count', (tester) async {
      await _find(tester, const Size(390, 2400));
      expect(find.text('3 exact matches, 1 close match'), findsOneWidget);
      expect(find.byKey(const ValueKey('find-table')), findsNothing);
      expect(find.byKey(const ValueKey('find-seller-l1')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
