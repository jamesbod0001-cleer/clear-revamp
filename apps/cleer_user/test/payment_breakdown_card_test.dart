import 'package:cleer/ui/core/widgets/payment_breakdown_card.dart';
import 'package:cleer_core/utils/fee_calculator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

String _total(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('payment-breakdown-total'))).data!;

void main() {
  testWidgets('buyer sees item, delivery, payment fee and the total they will be charged', (tester) async {
    await pumpScreen(tester, Scaffold(body: PaymentBreakdownCard(breakdown: PaymentBreakdown.of(item: 10000, delivery: 2500))));
    expect(find.text('Item'), findsOneWidget);
    expect(find.text('₦10,000'), findsOneWidget);
    expect(find.text('Delivery'), findsOneWidget);
    expect(find.text('₦2,500'), findsOneWidget);
    expect(find.text('Cleer fee'), findsOneWidget);
    expect(find.text('₦462.50'), findsOneWidget); // 2.5% of item plus delivery, plus ₦150
    expect(_total(tester), '₦12,962.50');
    await snap(tester, 'breakdown-buyer-delivery');
  });

  testWidgets('when the fee is split the buyer is told what the seller pays', (tester) async {
    await pumpScreen(tester, Scaffold(body: PaymentBreakdownCard(breakdown: PaymentBreakdown.of(item: 10000, feeBearer: 'SPLIT'))));
    expect(find.text('Deal amount'), findsOneWidget);
    expect(find.text('Delivery'), findsNothing);
    expect(find.text('The seller pays ₦200 of the payment fee.'), findsOneWidget);
    expect(_total(tester), '₦10,200');
  });

  testWidgets('seller sees what they receive, and that delivery is not theirs', (tester) async {
    await pumpScreen(
      tester,
      Scaffold(body: PaymentBreakdownCard(breakdown: PaymentBreakdown.of(item: 10000, delivery: 2500, feeBearer: 'RECIPIENT'), viewerIsBuyer: false)),
    );
    expect(find.text('Delivery is paid to the courier, not to you.'), findsOneWidget);
    expect(find.text('−₦462.50'), findsOneWidget);
    expect(find.text('You receive on release'), findsOneWidget);
    // ₦9,537.50 after the seller's fee share, less the ₦25 bank transfer charge shown on its own row.
    expect(find.text('Bank transfer charge'), findsOneWidget);
    expect(_total(tester), '₦9,512.50');
  });

  testWidgets('seller with their own rider is told the delivery money is theirs', (tester) async {
    await pumpScreen(
      tester,
      Scaffold(body: PaymentBreakdownCard(breakdown: PaymentBreakdown.of(item: 10000, delivery: 2500, feeBearer: 'RECIPIENT'), viewerIsBuyer: false, deliveryToSeller: true)),
    );
    expect(find.text('Delivery is for your own rider. You get it when the item arrives.'), findsOneWidget);
    expect(find.text('Delivery is paid to the courier, not to you.'), findsNothing);
    await snap(tester, 'breakdown-seller-own-rider');
  });

  testWidgets('a deal already paid under a retired fee-free promo still shows what was collected; a non-courier method explains itself', (tester) async {
    await pumpScreen(
      tester,
      Scaffold(body: PaymentBreakdownCard(breakdown: PaymentBreakdown.of(item: 4000, feeWaived: true), deliveryNote: 'You pay the rider separately.')),
    );
    expect(find.text('Free'), findsOneWidget);
    expect(find.text('You pay the rider separately.'), findsOneWidget);
    expect(_total(tester), '₦4,000');
  });
}
