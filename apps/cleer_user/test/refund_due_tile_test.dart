import 'package:cleer/domain/providers/v7/cancel_providers.dart';
import 'package:cleer/ui/cancel/cancel_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

void main() {
  Future<void> pump(WidgetTester tester, Map<String, dynamic> status) async {
    await pumpScreen(
      tester,
      const Scaffold(body: Column(children: [RefundStatusTile(agreementId: 'a')])),
      overrides: [refundStatusProvider('a').overrideWith((ref) async => status)],
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a paid, cancelled deal with no refund yet says the refund is being processed', (tester) async {
    await pump(tester, {'refundDue': true, 'refunds': const []});
    expect(find.text('Refund being processed'), findsOneWidget);
    expect(find.text('We are getting your refund ready. Its progress will show here.'), findsOneWidget);
  });

  testWidgets('a refund that could not start says our team is checking it, not that it is on its way', (tester) async {
    await pump(tester, {'refundDue': false, 'refundChecking': true, 'refunds': const []});
    expect(find.text('Refund being checked'), findsOneWidget);
    expect(find.text('Your refund needs a check by our team before it can start. We will update you here.'), findsOneWidget);
    expect(find.text('Refund being processed'), findsNothing);
  });

  testWidgets('a deal with nothing to refund shows no refund tile', (tester) async {
    await pump(tester, {'refundDue': false, 'refunds': const []});
    expect(find.text('Refund being processed'), findsNothing);
  });
}
