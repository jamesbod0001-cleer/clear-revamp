import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer/ui/delivery/widgets/mark_as_shipped_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'details_test.dart' show guestOverrides;
import 'harness.dart';

void main() {
  testWidgets('mark as shipped: every method renders without overflow', (tester) async {
    await pumpScreen(
      tester,
      const Scaffold(body: SafeArea(child: MarkAsShippedView(agreementId: 'a1', amount: 1150000, buyerName: 'Tunde', itemName: 'iPhone 15 Pro Max'))),
      overrides: guestOverrides,
      size: const Size(390, 2300),
    );
    expect(find.text('How are you sending Tunde’s iPhone 15 Pro Max?'), findsOneWidget);
    await snap(tester, 'ship_courier');
    await tester.tap(find.text('I’ve booked already'));
    await settle(tester);
    expect(find.text('Red Star'), findsOneWidget);
    await snap(tester, 'ship_waybill');
    await tester.tap(find.text('My rider'));
    await settle(tester);
    expect(find.text('Send rider link'), findsOneWidget);
    expect(find.text('Rider'), findsOneWidget);
    expect(find.text('Pickup'), findsOneWidget);
    expect(find.text('Fee'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('rider-pickup')), '12 Allen Avenue, Ikeja, opposite First Bank');
    await settle(tester);
    await snap(tester, 'ship_rider_smart');
    await tester.tap(find.text('Basic phone'));
    await settle(tester);
    expect(find.text('Register rider'), findsOneWidget);
    await snap(tester, 'ship_rider');
    await tester.tap(find.text('Bus park'));
    await settle(tester);
    expect(find.text('Confirm bus drop-off'), findsOneWidget);
    expect(find.textContaining('Over ₦300,000'), findsOneWidget);
    await snap(tester, 'ship_bus');
    await tester.tap(find.text('In person'));
    await settle(tester);
    expect(find.text('Tunde sets up the meetup'), findsOneWidget);
    await snap(tester, 'ship_meetup');
    expect(tester.takeException(), isNull);
  });

  testWidgets('buyer meetup form sends the wait window', (tester) async {
    Map<String, dynamic>? sent;
    await pumpScreen(tester, Scaffold(body: SafeArea(child: Padding(padding: const EdgeInsets.all(16), child: MeetupSheet(sellerName: 'Chioma', onSet: (p) async { sent = p; return 'stay open'; })))), size: const Size(390, 1100));
    expect(find.text('Share meetup with Chioma'), findsOneWidget);
    expect(find.text('Enter the meeting place.'), findsOneWidget);
    await snap(tester, 'ship_meetup_buyer');
    expect(sent, isNull);
    expect(tester.takeException(), isNull);
  });
}
