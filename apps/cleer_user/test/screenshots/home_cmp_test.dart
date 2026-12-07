import 'package:cleer/ui/home/home/view_model/notification_permission_view_model.dart';
import 'package:cleer/ui/home/home/widgets/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'details_test.dart' show guestOverrides;
import 'harness.dart';

class _NoNudge extends NotificationPermissionViewModel {
  @override
  Future<bool> checkAndShowNudge() async => false;
}

void main() {
  testWidgets('home in guest mode', (tester) async {
    await pumpScreen(tester, const HomeScreen(),
        size: const Size(390, 1900),
        overrides: [...guestOverrides, notificationPermissionViewModelProvider.overrideWith(_NoNudge.new)]);
    await tester.pump(const Duration(milliseconds: 500));
    await snap(tester, 'home');
    // Prototype: no separate abroad banner on Home; the Send funds card carries "Works from abroad".
    expect(find.text('Buying at home from abroad?'), findsNothing);
    expect(find.text('Works from abroad'), findsOneWidget);
    expect(find.text('Works from abroad'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
