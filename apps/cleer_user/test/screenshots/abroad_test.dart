import 'package:cleer/ui/auth/abroad/abroad_signup_screens.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';
import 'signup_test.dart' show signedOutOverrides;

void main() {
  testWidgets('ab1', (tester) async {
    await pumpScreen(tester, AbroadDetailsScreen(onContinue: () {}, onUseNigerianNumber: () {}), overrides: signedOutOverrides);
    await snap(tester, 'ab1');
  });
  testWidgets('ab4', (tester) async {
    await pumpScreen(tester, BankCheckScreen(onDone: () {}), overrides: signedOutOverrides);
    await snap(tester, 'ab4');
  });
  testWidgets('ab5', (tester) async {
    await pumpScreen(tester, SecureDeviceScreen(onDone: () {}), overrides: signedOutOverrides);
    await snap(tester, 'ab5');
  });
}
