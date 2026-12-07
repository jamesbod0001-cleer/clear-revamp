import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

void main() {
  testWidgets('meetup place search: results after a pause, choosing one pins the venue', (tester) async {
    final asked = <String>[];
    Future<List<Map<String, dynamic>>> search(String q) async {
      asked.add(q);
      return [{'name': 'Ikeja City Mall', 'address': 'Obafemi Awolowo Way, Ikeja, Lagos', 'lat': 6.6142, 'lng': 3.3573}];
    }
    await pumpScreen(tester, Scaffold(body: SafeArea(child: Padding(padding: const EdgeInsets.all(16),
        child: MeetupSheet(sellerName: 'Chioma', search: search, onSet: (p) async => null)))), size: const Size(390, 1200));
    expect(find.byKey(const ValueKey('meetupDropPin')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('meetupPlaceField')), 'Ik');
    await settle(tester);
    expect(asked, isEmpty);
    await tester.enterText(find.byKey(const ValueKey('meetupPlaceField')), 'Ikeja City');
    await tester.pump(const Duration(milliseconds: 200));
    expect(asked, isEmpty);
    await settle(tester);
    expect(asked, ['Ikeja City']);
    await tester.tap(find.byKey(const ValueKey('meetupPlaceResult:Ikeja City Mall')));
    await settle(tester);
    expect(find.byKey(const ValueKey('meetupPinnedLine')), findsOneWidget);
    expect(find.text('Obafemi Awolowo Way, Ikeja, Lagos'), findsOneWidget);
    expect(find.byKey(const ValueKey('meetupPlaceResult:Ikeja City Mall')), findsNothing);
    expect(asked, ['Ikeja City']);
    await snap(tester, 'ship_meetup_search');
    expect(tester.takeException(), isNull);
  });

  testWidgets('no results says what to do instead', (tester) async {
    await pumpScreen(tester, Scaffold(body: SafeArea(child: Padding(padding: const EdgeInsets.all(16),
        child: MeetupSheet(search: (_) async => const [], onSet: (p) async => null)))), size: const Size(390, 1200));
    await tester.enterText(find.byKey(const ValueKey('meetupPlaceField')), 'Nowhere place');
    await settle(tester);
    expect(find.textContaining('No places found'), findsOneWidget);
  });
}
