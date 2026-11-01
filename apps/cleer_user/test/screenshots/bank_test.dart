import 'package:cleer/ui/auth/abroad/abroad_signup_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';
import 'kyc_test.dart' show signedInOverrides;

void main() {
  testWidgets('ab4 interact', (tester) async {
    await pumpScreen(tester, BankCheckScreen(onDone: () {}), overrides: signedInOverrides);
    final chips = find.byType(InkWell);
    debugPrint('inkwells: ${chips.evaluate().length}');
    final gt = find.textContaining('GT');
    debugPrint('gt chips: ${gt.evaluate().length}');
    if (gt.evaluate().isNotEmpty) { await tester.tap(gt.first); await settle(tester); }
    final btn = find.byType(FilledButton);
    debugPrint('filled buttons: ${btn.evaluate().length} enabled: ${btn.evaluate().map((e) => (e.widget as FilledButton).onPressed != null).toList()}');
    await snap(tester, 'ab4b');
  });
}
