// Store-Wanted: what buyers near the seller's shop asked for on Find, with "I have it · send a price" and "Not mine".
import 'package:cleer/ui/storefront/widgets/wanted_near_you_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

void main() {
  testWidgets('the board’s wording, and Not mine hides a post on this phone', (tester) async {
    final asked = DateTime.now().subtract(const Duration(minutes: 12)).toUtc().toIso8601String();
    final hourAgo = DateTime.now().subtract(const Duration(minutes: 65)).toUtc().toIso8601String();
    await pumpScreen(tester, const WantedNearYouScreen(), size: const Size(390, 1200), overrides: [
      wantedHiddenStoreProvider.overrideWithValue(WantedHiddenStore.memory()),
      wantedNearYouProvider.overrideWith((ref) async => {
            'shopLive': true,
            'shopCity': 'Ikeja',
            'posts': [
              {'id': 'r1', 'item': '50kg bag of rice, long grain', 'area': 'Ikeja', 'budget': 90000, 'postedAt': asked, 'withinKm': 10},
              {'id': 'r2', 'item': 'Generator, 3.5kVA, fairly used', 'area': 'Ogba', 'budget': 250000, 'postedAt': hourAgo, 'withinKm': 5},
            ],
          }),
    ]);
    expect(find.text('Wanted near you'), findsOneWidget);
    expect(find.text('Buyers near your shop asked for these on Find. Reply with a price and they can pay you through Cleer.'), findsOneWidget);
    expect(find.text('Ikeja · within 10 km · asked 12 min ago'), findsOneWidget);
    expect(find.text('Ogba · within 5 km · asked 1 hour ago'), findsOneWidget);
    expect(find.text('Up to ₦90,000'), findsOneWidget);
    expect(find.text('I have it · send a price'), findsNWidgets(2));
    expect(find.text('Buyers see your price, distance and trust score, not your phone number.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('wanted-not-mine-r2')));
    await tester.pumpAndSettle();
    expect(find.text('Generator, 3.5kVA, fairly used'), findsNothing);
    expect(find.text('50kg bag of rice, long grain'), findsOneWidget);
  });
}
