import 'package:cleer/ui/delivery/widgets/delivery_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'details_test.dart' show guestOverrides;
import 'harness.dart';

void main() {
  testWidgets('delivery buyer', (tester) async {
    await pumpScreen(tester, const DeliveryScreen(agreementId: 'a1'), overrides: guestOverrides);
    await tester.pump(const Duration(milliseconds: 300));
    await settleArt(tester);
    await snap(tester, 'delivery');
    expect(find.byType(Scaffold), findsWidgets);
  });
}
