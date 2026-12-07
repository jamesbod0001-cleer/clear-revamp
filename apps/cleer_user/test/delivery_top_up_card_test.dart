import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/delivery/widgets/delivery_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

void main() {
  const asked = RiderPayment(id: 'dlv-topup-a-1', amount: 500, status: 'AWAITING_FUNDING');
  const paid = RiderPayment(id: 'dlv-topup-a-1', amount: 500, status: 'FUNDED');

  testWidgets('the buyer is told why more is asked for and can pay it; the seller only waits', (tester) async {
    await pumpScreen(tester, const Scaffold(body: Column(children: [DeliveryTopUpCard(payment: asked, isSeller: false)])));
    expect(find.text('Extra delivery cost'), findsOneWidget);
    expect(find.textContaining('Courier prices went up. The seller asks you to add ₦500'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Pay ₦500'), findsOneWidget);

    await pumpScreen(tester, const Scaffold(body: Column(children: [DeliveryTopUpCard(payment: asked, isSeller: true)])));
    expect(find.text('Waiting for the buyer to pay ₦500 extra for delivery.'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('once paid there is nothing left to pay', (tester) async {
    await pumpScreen(tester, const Scaffold(body: Column(children: [DeliveryTopUpCard(payment: paid, isSeller: false)])));
    expect(find.text('The extra ₦500 for delivery is paid.'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });
}
